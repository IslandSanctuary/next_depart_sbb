package main

import (
	"errors"
	"flag"
	"fmt"
	"os"
	"strings"
	"time"
)

const defaultRefresh = 60 * time.Second

var errFlagParse = errors.New("flag parse error")

func main() {
	if err := run(os.Args[1:]); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return
		}
		if errors.Is(err, errFlagParse) {
			os.Exit(2)
		}
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(args []string) error {
	flags := flag.NewFlagSet("next_depart_sbb", flag.ContinueOnError)
	refresh := flags.Duration("refresh", defaultRefresh, "refresh interval for the interactive board (TUI only)")
	flags.Usage = func() {
		fmt.Fprintf(flags.Output(), "Usage: %s [-refresh duration] [once [station...]]\n\n", flags.Name())
		fmt.Fprintln(flags.Output(), "Without a subcommand the interactive departure board starts when stdin is a terminal; otherwise the one-shot mode runs.")
		fmt.Fprintln(flags.Output(), "\nFlags:")
		flags.PrintDefaults()
	}
	if err := flags.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return err
		}
		// The flag package has already printed the error and usage.
		return errFlagParse
	}

	rest := flags.Args()
	if len(rest) > 0 {
		switch rest[0] {
		case "once":
			if *refresh != defaultRefresh {
				return errors.New("-refresh is only supported for the interactive board")
			}
			for _, arg := range rest[1:] {
				if strings.HasPrefix(arg, "-") {
					return fmt.Errorf("once does not accept flags: %s", arg)
				}
			}
			return runOnce(rest[1:])
		default:
			return fmt.Errorf("unknown command %q (expected \"once\")", rest[0])
		}
	}

	if !stdinIsTerminal() {
		if *refresh != defaultRefresh {
			return errors.New("-refresh is only supported for the interactive board")
		}
		return runOnce(nil)
	}

	if *refresh <= 0 {
		return fmt.Errorf("refresh interval must be positive, got %s", *refresh)
	}
	return runTUI(*refresh)
}

func stdinIsTerminal() bool {
	info, err := os.Stdin.Stat()
	return err == nil && info.Mode()&os.ModeCharDevice != 0
}
