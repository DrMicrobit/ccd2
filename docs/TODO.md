# TODO

## Code

- **Check port forwarding on Windows**, with WSL and with Hyper-V: does `http://localhost:8000` open
  with `--ports 8000` (podman gets `-p 127.0.0.1:...`), and what does `:lan` need so that others can
  open it? Then correct "Troubleshooting" in `windows.md`, which says that it is not tested.

## Documentation

- **More walkthroughs**, one at a time: analyse logs or data (`python`); one script for several
  systems (`scriptdev`).
- **Check `walkthroughs/chess-club.md` on Windows and macOS**: `localhost:5173` in the browser of
  the host, and SQLite in the project folder. The run was on Linux.
- **Run `walkthroughs/web-game.md` again**: in section 5 the browser of the project's Playwright is
  missing. With the current rules, a new project uses a version whose browser is there.
- **Show how to let an agent write a kit or profile**, in `customising.md`; the README recommends
  it. To explain: the agent of a normal project does not see the ccd2 directory, and building the
  result in a container needs the profile `ccd2dev` and an open firewall.
