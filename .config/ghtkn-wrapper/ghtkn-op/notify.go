package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
)

// The 1Password app names only the terminal when it asks for Touch ID, so post a notification just before asking
// that says which command triggered it. A Touch ID prompt with no such notification came from something else.
// notifyTouchID is a copy shared with gcloud-op; keep the two in step.
func notifyTouchID(tool, operation string) {
	cwd, _ := os.Getwd()
	// Only the body shows reliably, so it carries both the operation and where it came from.
	message := truncate(shorten(operation), 80) + "\nin " + filepath.Base(cwd) + " from " +
		strings.Join(ancestors(os.Getppid(), 5), " ← ")
	//nolint:gosec // The texts are passed as arguments, not as AppleScript source.
	exec.Command("osascript",
		"-e", "on run argv",
		"-e", "display notification (item 1 of argv) with title (item 2 of argv) subtitle (item 3 of argv)",
		"-e", "end run",
		message, "Touch ID for "+tool, tool).Run() //nolint:errcheck
}

// shorten drops `-C <dir>` and keeps only the last element of absolute paths, which otherwise fill the line.
func shorten(command string) string {
	fields := strings.Fields(command)
	out := make([]string, 0, len(fields))
	for i := 0; i < len(fields); i++ {
		switch {
		case fields[i] == "-C" && i+1 < len(fields):
			i++
		case strings.HasPrefix(fields[i], "/"):
			out = append(out, filepath.Base(fields[i]))
		default:
			out = append(out, fields[i])
		}
	}
	return strings.Join(out, " ")
}

// ancestors returns the command names of the parent processes, nearest first, skipping shells run by scripts.
func ancestors(pid, limit int) []string {
	var names []string
	for pid > 1 && len(names) < limit {
		ppid, name, ok := processInfo(pid)
		if !ok {
			break
		}
		if name != "sh" && name != "bash" {
			names = append(names, name)
		}
		pid = ppid
	}
	return names
}

// gitCommand returns the command line of the nearest git ancestor, e.g. "git push origin main".
func gitCommand() string {
	pid := os.Getppid()
	for i := 0; pid > 1 && i < 10; i++ {
		ppid, name, ok := processInfo(pid)
		if !ok {
			break
		}
		if name == "git" {
			out, err := exec.Command("ps", "-o", "command=", "-p", strconv.Itoa(pid)).Output() //nolint:gosec
			if err == nil {
				return strings.TrimSpace(string(out))
			}
		}
		pid = ppid
	}
	return ""
}

func processInfo(pid int) (int, string, bool) {
	out, err := exec.Command("ps", "-o", "ppid=,comm=", "-p", strconv.Itoa(pid)).Output() //nolint:gosec
	if err != nil {
		return 0, "", false
	}
	fields := strings.Fields(string(out))
	if len(fields) < 2 {
		return 0, "", false
	}
	ppid, err := strconv.Atoi(fields[0])
	if err != nil {
		return 0, "", false
	}
	// A login shell shows up as "-zsh".
	return ppid, strings.TrimPrefix(filepath.Base(strings.Join(fields[1:], " ")), "-"), true
}

func truncate(s string, n int) string {
	if r := []rune(s); len(r) > n {
		return string(r[:n-1]) + "…"
	}
	return s
}
