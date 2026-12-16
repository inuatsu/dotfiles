// gcloud-op runs gcloud with user credentials kept in a 1Password document. It reads the document through the
// 1Password app, which asks for Touch ID every time, writes it to a private temporary directory only while gcloud
// runs, and passes it with CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE. Afterwards it deletes the file and the access
// tokens gcloud cached in access_tokens.db.
//
//	gcloud-op [gcloud args...]
package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/1password/onepassword-sdk-go"
)

const version = "0.1.0"

func main() {
	os.Exit(run(os.Args[1:]))
}

func run(args []string) int {
	signals := make(chan os.Signal, 1)
	signal.Notify(signals, os.Interrupt, syscall.SIGTERM, syscall.SIGHUP)
	defer signal.Stop(signals)

	tmpDir, err := os.MkdirTemp("", "gcloud-op-")
	if err != nil {
		fmt.Fprintln(os.Stderr, "gcloud-op:", err)
		return 1
	}
	defer cleanUp(tmpDir)

	notifyTouchID("gcloud-op", strings.TrimSpace("gcloud "+strings.Join(args, " ")))
	credentials, err := readDocument(context.Background())
	if err != nil {
		fmt.Fprintln(os.Stderr, "gcloud-op: read the credentials from 1Password:", err)
		return 1
	}
	path := filepath.Join(tmpDir, "credentials.json")
	err = os.WriteFile(path, credentials, 0o600)
	clear(credentials)
	if err != nil {
		fmt.Fprintln(os.Stderr, "gcloud-op:", err)
		return 1
	}

	cmd := exec.Command("gcloud", args...)
	cmd.Stdin, cmd.Stdout, cmd.Stderr = os.Stdin, os.Stdout, os.Stderr
	cmd.Env = append(os.Environ(), "CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE="+path)
	if err := cmd.Start(); err != nil {
		fmt.Fprintln(os.Stderr, "gcloud-op:", err)
		return 127
	}
	// Ctrl-C reaches gcloud from the terminal by itself. Pass on the others, and keep running to clean up.
	go func() {
		for s := range signals {
			if s != os.Interrupt {
				cmd.Process.Signal(s) //nolint:errcheck
			}
		}
	}()
	err = cmd.Wait()
	var exitErr *exec.ExitError
	if errors.As(err, &exitErr) {
		return exitErr.ExitCode()
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "gcloud-op:", err)
		return 1
	}
	return 0
}

func cleanUp(tmpDir string) {
	os.RemoveAll(tmpDir) //nolint:errcheck
	config := os.Getenv("CLOUDSDK_CONFIG")
	if config == "" {
		home, err := os.UserHomeDir()
		if err != nil {
			return
		}
		config = filepath.Join(home, ".config", "gcloud")
	}
	matches, _ := filepath.Glob(filepath.Join(config, "access_tokens.db*"))
	for _, m := range matches {
		os.Remove(m) //nolint:errcheck
	}
}

func readDocument(ctx context.Context) ([]byte, error) {
	account, err := setting("GCLOUD_OP_ACCOUNT", "")
	if err != nil {
		return nil, err
	}
	vaultName, _ := setting("GCLOUD_OP_VAULT", "Personal")
	itemName, _ := setting("GCLOUD_OP_ITEM", "gcloud credentials")

	// Touch ID waits for the user, so allow time for it but don't hang forever.
	ctx, cancel := context.WithTimeout(ctx, 2*time.Minute)
	defer cancel()
	client, err := onepassword.NewClient(ctx,
		onepassword.WithDesktopAppIntegration(account),
		onepassword.WithIntegrationInfo("gcloud-op", version))
	if err != nil {
		return nil, err
	}
	vaults, err := client.Vaults().List(ctx)
	if err != nil {
		return nil, err
	}
	vaultID := ""
	titles := make([]string, 0, len(vaults))
	for _, v := range vaults {
		titles = append(titles, strconv.Quote(v.Title))
		if v.Title == vaultName {
			vaultID = v.ID
		}
	}
	if vaultID == "" {
		return nil, fmt.Errorf("vault %q is not found; the vaults are %s", vaultName, strings.Join(titles, ", "))
	}
	items, err := client.Items().List(ctx, vaultID)
	if err != nil {
		return nil, err
	}
	itemID := ""
	for _, i := range items {
		if i.Title == itemName && i.Category == onepassword.ItemCategoryDocument {
			itemID = i.ID
		}
	}
	if itemID == "" {
		return nil, fmt.Errorf("document %q is not found in vault %q", itemName, vaultName)
	}
	item, err := client.Items().Get(ctx, vaultID, itemID)
	if err != nil {
		return nil, err
	}
	if item.Document == nil {
		return nil, fmt.Errorf("item %q has no document", itemName)
	}
	return client.Items().Files().Read(ctx, vaultID, itemID, *item.Document)
}

// setting returns the environment variable, or else the default, or else ~/.config/gcloud-op/<name in lower case>.
func setting(name, fallback string) (string, error) {
	if v := os.Getenv(name); v != "" {
		return v, nil
	}
	if fallback != "" {
		return fallback, nil
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return "", err
	}
	file := filepath.Join(home, ".config", "gcloud-op", strings.ToLower(strings.TrimPrefix(name, "GCLOUD_OP_")))
	b, err := os.ReadFile(file)
	if err != nil {
		return "", fmt.Errorf("set %s or write it to %s: %w", name, file, err)
	}
	return strings.TrimSpace(string(b)), nil
}
