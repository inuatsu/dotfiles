// ghtkn-op keeps the ghtkn agent locked except while a command needs a token. It reads the agent passphrase
// from 1Password through the 1Password app, which asks for Touch ID every time, unlocks the agent, and locks
// it again as soon as the command ends. The passphrase stays in this process and never reaches a shell.
//
//	ghtkn-op run -- <command> [args...]           unlock, run the command, lock
//	ghtkn-op exec -e <NAME> -- <command> [args...] unlock, get a token with `ghtkn get`, lock, then run the
//	                                               command with the token in the environment variable NAME
package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"time"

	"github.com/1password/onepassword-sdk-go"
	"github.com/suzuki-shunsuke/ghtkn-go-sdk/ghtkn/backend/agent"
)

const (
	defaultPassphraseRef = "op://Employee/ghtkn agent passphrase/password"
	version              = "0.1.0"
)

func main() {
	os.Exit(run(os.Args[1:]))
}

func run(args []string) int {
	switch {
	case len(args) >= 3 && args[0] == "run" && args[1] == "--":
		return runCommand(args[2:])
	case len(args) >= 5 && args[0] == "exec" && args[1] == "-e" && args[3] == "--":
		return execWithToken(args[2], args[4:])
	}
	fmt.Fprintln(os.Stderr, "usage: ghtkn-op run -- <command> [args...]\n       ghtkn-op exec -e <NAME> -- <command> [args...]")
	return 2
}

func runCommand(command []string) int {
	code := 0
	operation := gitCommand()
	if operation == "" {
		operation = strings.Join(command, " ")
	}
	err := whileUnlocked(operation, func() error {
		cmd := exec.Command(command[0], command[1:]...) //nolint:gosec // The caller chooses the command on purpose.
		cmd.Stdin, cmd.Stdout, cmd.Stderr = os.Stdin, os.Stdout, os.Stderr
		err := cmd.Run()
		var exitErr *exec.ExitError
		if errors.As(err, &exitErr) {
			code = exitErr.ExitCode()
			return nil
		}
		return err
	})
	if err != nil {
		fmt.Fprintln(os.Stderr, "ghtkn-op:", err)
		return 1
	}
	return code
}

func execWithToken(name string, command []string) int {
	var token bytes.Buffer
	err := whileUnlocked(strings.Join(command, " "), func() error {
		cmd := exec.Command("ghtkn", "get") //nolint:gosec
		cmd.Stdout, cmd.Stderr = &token, os.Stderr
		return cmd.Run()
	})
	if err != nil {
		fmt.Fprintln(os.Stderr, "ghtkn-op: get a token:", err)
		fmt.Fprintln(os.Stderr, "If the token expired (8 hours), run `ghtkn auth` (add the app name for other apps).")
		return 1
	}
	path, err := exec.LookPath(command[0])
	if err != nil {
		fmt.Fprintln(os.Stderr, "ghtkn-op:", err)
		return 127
	}
	env := append(os.Environ(), name+"="+strings.TrimSpace(token.String()))
	err = syscall.Exec(path, command, env) //nolint:gosec
	fmt.Fprintln(os.Stderr, "ghtkn-op:", err)
	return 126
}

// whileUnlocked runs fn with the agent unlocked and locks the agent afterwards, even if fn fails or the user
// presses Ctrl-C. Concurrent callers wait for each other, so one can't lock the agent while another still needs it.
func whileUnlocked(operation string, fn func() error) error {
	signals := make(chan os.Signal, 1)
	signal.Notify(signals, os.Interrupt, syscall.SIGTERM, syscall.SIGHUP)
	defer signal.Stop(signals)

	socket, err := agent.SocketPath(os.Getenv, runtime.GOOS)
	if err != nil {
		return err
	}
	release, err := lockFile(filepath.Join(filepath.Dir(socket), "ghtkn-op.lock"))
	if err != nil {
		return err
	}
	defer release()

	ctx := context.Background()
	status, err := agent.Send(ctx, socket, &agent.Request{Command: agent.CommandStatus})
	if err != nil {
		return err
	}
	defer func() {
		if resp, err := agent.Send(ctx, socket, &agent.Request{Command: agent.CommandLock}); err != nil || !resp.OK {
			fmt.Fprintln(os.Stderr, "ghtkn-op: could not lock the ghtkn agent; run `ghtkn agent lock`")
		}
	}()
	if status.Locked {
		notifyTouchID("ghtkn-op", operation)
		if err := unlock(ctx, socket); err != nil {
			return err
		}
	}
	return fn()
}

func unlock(ctx context.Context, socket string) error {
	passphrase, err := readPassphrase(ctx)
	if err != nil {
		return fmt.Errorf("read the passphrase from 1Password: %w", err)
	}
	secret := agent.SecretBytes(passphrase)
	defer secret.Zero()
	resp, err := agent.Send(ctx, socket, &agent.Request{Command: agent.CommandUnlock, Passphrase: secret})
	if err != nil {
		return err
	}
	if !resp.OK {
		return fmt.Errorf("unlock the ghtkn agent: %s", resp.Error)
	}
	return nil
}

func readPassphrase(ctx context.Context) ([]byte, error) {
	account := os.Getenv("GHTKN_OP_ACCOUNT")
	if account == "" {
		home, err := os.UserHomeDir()
		if err != nil {
			return nil, err
		}
		b, err := os.ReadFile(filepath.Join(home, ".config", "ghtkn", "op-account"))
		if err != nil {
			return nil, fmt.Errorf("set GHTKN_OP_ACCOUNT or write the 1Password account name to ~/.config/ghtkn/op-account: %w", err)
		}
		account = strings.TrimSpace(string(b))
	}
	ref := os.Getenv("GHTKN_OP_PASSPHRASE_REF")
	if ref == "" {
		ref = defaultPassphraseRef
	}
	// Touch ID waits for the user, so allow time for it but don't hang forever.
	ctx, cancel := context.WithTimeout(ctx, 2*time.Minute)
	defer cancel()
	client, err := onepassword.NewClient(ctx,
		onepassword.WithDesktopAppIntegration(account),
		onepassword.WithIntegrationInfo("ghtkn-op", version))
	if err != nil {
		return nil, err
	}
	passphrase, err := client.Secrets().Resolve(ctx, ref)
	if err != nil {
		return nil, err
	}
	return []byte(passphrase), nil
}

func lockFile(path string) (func(), error) {
	f, err := os.OpenFile(path, os.O_CREATE|os.O_RDWR, 0o600) //nolint:gosec
	if err != nil {
		return nil, err
	}
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX); err != nil {
		f.Close() //nolint:errcheck
		return nil, err
	}
	return func() { f.Close() }, nil //nolint:errcheck
}
