package main

import (
	"errors"
	"flag"
	"fmt"
	"os"
	"time"
)

const defaultRefresh = 60 * time.Second

func main() {
	if err := run(os.Args[1:]); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return
		}
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(args []string) error {
	flags := flag.NewFlagSet("next_depart_sbb", flag.ContinueOnError)
	refresh := flags.Duration("refresh", defaultRefresh, "refresh interval for the TUI")
	flags.Usage = func() {
		fmt.Fprintf(flags.Output(), "Usage: %s [-refresh duration] [once [station...]]\n\n", flags.Name())
		fmt.Fprintln(flags.Output(), "Without a subcommand the interactive departure board starts when stdin is a terminal; otherwise the one-shot mode runs.")
		fmt.Fprintln(flags.Output(), "\nFlags:")
		flags.PrintDefaults()
	}
	if err := flags.Parse(args); err != nil {
		return err
	}

	rest := flags.Args()
	if len(rest) > 0 {
		switch rest[0] {
		case "once":
			return runOnce(rest[1:])
		default:
			return fmt.Errorf("unknown command %q (expected \"once\")", rest[0])
		}
	}

	if !stdinIsTerminal() {
		return runOnce(nil)
	}

	// The interactive TUI arrives in a later step; keep the one-shot flow for
	// bare terminal invocations until then.
	_ = refresh
	return runOnce(nil)
}

func stdinIsTerminal() bool {
	info, err := os.Stdin.Stat()
	return err == nil && info.Mode()&os.ModeCharDevice != 0
}
