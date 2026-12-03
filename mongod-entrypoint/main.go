// mongod-entrypoint runs mongod. On the first start with an empty data directory it creates
// the root user from MONGO_INITDB_ROOT_USERNAME and MONGO_INITDB_ROOT_PASSWORD, as the
// official mongo image does, and from then on runs mongod with --auth.
package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"strings"
	"syscall"
	"time"
)

const (
	mongod   = "/usr/bin/mongod"
	initPort = "27017"
)

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "mongod-entrypoint:", err)
		os.Exit(1)
	}
}

func run(args []string) error {
	if len(args) > 0 && (args[0] == "mongod" || args[0] == mongod) {
		args = args[1:]
	}
	user, err := setting("MONGO_INITDB_ROOT_USERNAME")
	if err != nil {
		return err
	}
	pass, err := setting("MONGO_INITDB_ROOT_PASSWORD")
	if err != nil {
		return err
	}
	if (user == "") != (pass == "") {
		return errors.New("set both MONGO_INITDB_ROOT_USERNAME and MONGO_INITDB_ROOT_PASSWORD, or neither")
	}
	if user != "" {
		dbpath := value(args, "--dbpath", "/data/db")
		if _, err := os.Stat(dbpath + "/WiredTiger"); errors.Is(err, os.ErrNotExist) {
			if err := createRoot(args, user, pass); err != nil {
				return err
			}
		} else if err != nil {
			return err
		}
		if !has(args, "--auth") {
			args = append(args, "--auth")
		}
	}
	for _, k := range []string{"MONGO_INITDB_ROOT_USERNAME", "MONGO_INITDB_ROOT_PASSWORD"} {
		os.Unsetenv(k)
		os.Unsetenv(k + "_FILE")
	}
	return syscall.Exec(mongod, append([]string{mongod}, args...), os.Environ())
}

// setting reads NAME, or the file NAME_FILE names, such as a mounted secret.
func setting(name string) (string, error) {
	v, f := os.Getenv(name), os.Getenv(name+"_FILE")
	if v != "" && f != "" {
		return "", fmt.Errorf("set %s or %s_FILE, not both", name, name)
	}
	if f == "" {
		return v, nil
	}
	b, err := os.ReadFile(f)
	if err != nil {
		return "", fmt.Errorf("%s_FILE: %w", name, err)
	}
	return strings.TrimRight(string(b), "\r\n"), nil
}

// createRoot starts mongod on 127.0.0.1 only, without access control, creates the user and
// stops it again. Options that would block the local connection are left out for this start.
func createRoot(args []string, user, pass string) error {
	tmp := without(args, "--auth", "--bind_ip_all", "--fork", "--noauth")
	for _, f := range []string{"--bind_ip", "--port", "--replSet", "--keyFile", "--tlsMode", "--sslMode", "--clusterAuthMode"} {
		tmp = withoutValue(tmp, f)
	}
	if has(tmp, "--tlsCertificateKeyFile") {
		tmp = append(tmp, "--tlsMode", "preferTLS", "--tlsAllowConnectionsWithoutCertificates")
	}
	tmp = append(tmp, "--bind_ip", "127.0.0.1", "--port", initPort)

	fmt.Fprintln(os.Stderr, "mongod-entrypoint: empty data directory, creating the root user")
	cmd := exec.Command(mongod, tmp...)
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	if err := cmd.Start(); err != nil {
		return err
	}
	exited := make(chan error, 1)
	go func() { exited <- cmd.Wait() }()

	addr := "127.0.0.1:" + initPort
	err := waitReady(addr, exited)
	if err == nil {
		err = command(addr, doc{
			{"createUser", user}, {"pwd", pass},
			{"roles", []any{doc{{"role", "root"}, {"db", "admin"}}}},
			{"$db", "admin"},
		})
	}
	cmd.Process.Signal(syscall.SIGTERM)
	select {
	case werr := <-exited:
		if err == nil && werr != nil {
			err = fmt.Errorf("mongod stopped with %w", werr)
		}
	case <-time.After(2 * time.Minute):
		cmd.Process.Kill()
		if err == nil {
			err = errors.New("mongod did not stop after creating the root user")
		}
	}
	if err != nil {
		return fmt.Errorf("creating the root user: %w", err)
	}
	fmt.Fprintf(os.Stderr, "mongod-entrypoint: created root user %q\n", user)
	return nil
}

func waitReady(addr string, exited chan error) error {
	deadline := time.Now().Add(2 * time.Minute)
	for {
		err := command(addr, doc{{"ping", int32(1)}, {"$db", "admin"}})
		if err == nil {
			return nil
		}
		select {
		case werr := <-exited:
			exited <- werr
			return fmt.Errorf("mongod exited before it was ready: %v", werr)
		case <-time.After(500 * time.Millisecond):
		}
		if time.Now().After(deadline) {
			return fmt.Errorf("mongod not ready: %w", err)
		}
	}
}

// Flags are matched as "--name value" or "--name=value".
func has(args []string, flag string) bool {
	for _, a := range args {
		if a == flag || strings.HasPrefix(a, flag+"=") {
			return true
		}
	}
	return false
}

func value(args []string, flag, def string) string {
	for i, a := range args {
		if a == flag && i+1 < len(args) {
			return args[i+1]
		}
		if strings.HasPrefix(a, flag+"=") {
			return strings.TrimPrefix(a, flag+"=")
		}
	}
	return def
}

func without(args []string, flags ...string) []string {
	out := []string{}
	for _, a := range args {
		drop := false
		for _, f := range flags {
			drop = drop || a == f
		}
		if !drop {
			out = append(out, a)
		}
	}
	return out
}

func withoutValue(args []string, flag string) []string {
	out := []string{}
	for i := 0; i < len(args); i++ {
		switch {
		case args[i] == flag:
			i++
		case strings.HasPrefix(args[i], flag+"="):
		default:
			out = append(out, args[i])
		}
	}
	return out
}
