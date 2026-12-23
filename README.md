# ccd2

Let AI agents run unattended in a walled-off part of your computer, they see just the files you
allow them to see, and they can just reach those parts of the internet or an intranet you allow
them to reach.

ccd2 runs on Windows, macOS and Linux.

The only agent it currently supports is Claude Code from Anthropic.

## Why?

The script nobody dares to touch. The log file with 200,000 lines. The small web tool your team has
wanted for two years. Give the job to an AI agent and do something else while it works.

An agent that asks for permission every minute does not save you time. One that may do anything on
your computer or reach any part of a network is a risk. ccd2 gives the agent a workspace of its own:
there it can work freely, with the tools it needs. Of your own documents, it sees only the project
you give it.

## What You Can Do with It

Most things that can be done on a Linux command line. Here are a few examples, with profiles that
come with ccd2.

A *profile* is a set of tools on top of a small Linux system. You choose one per project and can
change it at any time.

| The job | What ccd2 brings | Profile |
|---|---|---|
| **Understand old code**: what does it do, where are the risks, what is missing in the documentation? | A small workspace with Claude Code and git, ready to use | `claude-minimal` |
| **Analyse logs and data**: find the errors, count them, see what they have in common | Python. For extra Python packages, [allow their server](docs/how-it-works.md#what-you-can-change) first | `python` |
| **Write or repair scripts** that must run on several systems | bash, PowerShell 7, the old bash version of macOS, and tools that check scripts for mistakes | `scriptdev` |
| **Build a small web tool** or a browser game | Node.js, example rules for the agent, and a browser in which it tests its own work ([set up once](docs/guide.md#web-development)) | `web` |

There is no ready-made profile for Java, .NET, Go or Rust. The agent can read and explain such code,
but to build it you must first [add the tools](docs/customising.md#a-new-kit). You need not do this
by hand: let Claude Code write the profile for you.

## Install It

One command does the work. It installs what is missing (podman, on Windows also WSL), sets up a
firewall for the agent and prepares the first workspace. If a step fails, run the same command
again: it skips what is done.

First unpack ccd2 into a folder of its own, for example the one shown here. Then open a terminal.

**Windows 10 or 11**, in PowerShell, not as administrator:

```powershell
cd C:\tools\ccd2
.\homewindows_easyinstall.cmd
```

Windows may ask for an administrator password. If WSL was missing, the script installs it and then
asks you to restart Windows: after that, run the command again. Details:
[ccd on Windows](docs/windows.md#easy-install).

**macOS** on a Mac with Apple silicon:

```bash
cd ~/tools/ccd2
bash homemac_easyinstall.command
```

It asks for an administrator password. Details: [ccd on macOS](docs/macos.md#easy-install).

**Linux**: Debian 12 or newer, Ubuntu 24.04 or newer, and other systems with podman 4.3 or newer:

```bash
cd ~/tools/ccd2
bash homelinux_easyinstall.sh
```

It uses `sudo` if packages are missing. Details: [ccd on Linux](docs/linux.md#easy-install).

Did you get ccd2 from your company, with a file such as `acme_easyinstall.cmd`? Then run that file
instead.

You also need access to Claude Code: a paid Claude plan, an Anthropic API account, or the access
your company gives you.

## Your First Project

Take some code that you inherited and let the agent explain it. The examples are for macOS and
Linux; on Windows, use paths such as `C:\projects\oldtool`.

1. Open a new terminal and create a *project home*, the folder for a project and its settings:

   ```bash
   ccd init ~/projects/oldtool
   ```

2. Put a copy of the code into the folder `oldtool` inside it, for example with git:

   ```bash
   git clone https://example.com/oldtool.git ~/projects/oldtool/oldtool
   ```

   ```text
   ~/projects/oldtool/        the project home
     ccd2.conf                the settings; the agent cannot see them
     oldtool/                 the project; the agent works here
   ```

3. Start the workspace:

   ```bash
   ccd ~/projects/oldtool
   ```

   Claude Code starts in it. The first time, it asks you to log in and to confirm a few things. If
   it does not ask for a login, type `/login`.

4. Tell the agent what you want:

   ```text
   Explain this project to me: what it does, how it is built, and how to run it. Then list the
   five parts that are most likely to cause trouble, and say why. Do not change any files.
   ```

To stop, leave Claude Code with `/exit`. Your project stays where it is, and
`ccd ~/projects/oldtool` starts the workspace again.

What comes back, and how far can you trust it? The walkthrough
[Understand Old Code](docs/walkthroughs/old-code.md) shows it with a real old tool. For a longer
example, let the agent write a [browser game](docs/walkthroughs/web-game.md): you correct its plan,
it works and tests alone, and you check the result. The next step is a
[web application with a database](docs/walkthroughs/chess-club.md), built from rough notes.

## What Is Protected, and What Is Not

- **Your other files are protected.** The agent cannot open your documents, mails or other projects,
  unless you share them with it.
- **The project is not.** The agent can change and delete everything in it. Use git or keep a copy.
- **Your code leaves your computer.** What the agent reads goes to Anthropic, or to the AI service
  of your company. Check that you may do this with the code in question.
- **The firewall limits the rest.** The easy install turns one on. It is a short list of internet
  addresses the agent may reach, among them Anthropic and GitHub.

[How ccd2 Works](docs/how-it-works.md) has the exact list. It also shows in a few minutes what
happens where, and which settings you can change.

### Skipping Permission Prompts

Claude Code normally asks before it runs a command. In a ccd2 workspace you can do without that:

| Profile | How to start Claude Code |
|---|---|
| `claude-minimal` | Starts by itself and **does not ask** |
| All others with Claude Code | You get a command line. `claude` asks, `ccy` does not |

To make `claude-minimal` ask, write this into the project's `ccd2.conf`:

```ini
profile=claude-minimal
cmd=claude
```

Remove the `cmd=` line if you later change to another profile.

## Everyday Commands

```bash
ccd ~/projects/oldtool                     # Start the workspace
ccd --profile python ~/projects/oldtool    # Change the profile; ccd remembers it
ccd --ports 8000 ~/projects/oldtool        # Open web pages of the workspace in your browser
ccd --mount ~/specs ~/projects/oldtool     # Show the agent one more folder, read-only
ccd --update-claude ~/projects/oldtool     # Update Claude Code (not on Windows yet)
ccd profiles                               # List all profiles
ccd --help                                 # Show the common options
```

The first start with another profile takes several minutes, because ccd2 builds the workspace.

## Customising

Is a tool missing? You can put together your own profile, or add new tools as a *kit*:
[Customising](docs/customising.md). `ccd profiles --details` shows what the existing ones are made
of.

## Where to Read On

### For users

- [How ccd2 Works](docs/how-it-works.md): the idea, the protection, the settings
- [Walkthrough: understand old code](docs/walkthroughs/old-code.md): ask, check the answers, and
  have the missing documentation written
- [Walkthrough: a browser game](docs/walkthroughs/web-game.md): plan, build, test and change it, on
  Windows, macOS and Linux
- [Walkthrough: a web application](docs/walkthroughs/chess-club.md): from rough notes to an
  application with a database, whose server you use in your own browser
- [Walkthrough for absolute beginners](docs/walkthroughs/quickdemo.md): the same game on Windows,
  each click explained
- [Guide](docs/guide.md): all options and settings, and
  [Troubleshooting](docs/guide.md#troubleshooting)
- Your system: [Windows](docs/windows.md), [macOS](docs/macos.md), [Linux](docs/linux.md)

### For those who prepare ccd2 for a company or team

- [Site packages](docs/admin/site-package.md): put the settings of your site together once, so that
  your users only run one file
- [Company networks](docs/admin/company-network.md): LLM gateway, proxy, certificates, computers
  without internet
- [Firewall profiles](docs/admin/firewall-profiles.md): what the agents of your site may reach

### For those who work on ccd2 itself

- [Developing ccd](docs/maintainer/development.md) and the
  [architecture decisions](docs/architecture/overview.md)

## The Name

ccd2 is "ccd squared", the *Cognitive Collaboration Director via Customisable Container
Decks*. You only ever type `ccd`.

## Contributing

ccd2 is on GitHub, but I do not accept pull requests for the time being: I do not have the time to
check them.

Have you added something useful? Then [open an issue](https://github.com/DrMicrobit/ccd2/issues),
say what it does, and paste the prompt you used to make it. If I accept the issue, I will recreate
the change on my system from your prompt.

## Copyright and Authors

Copyright (c) 2026 Bastien Chevreux. ccd2 is under the [MIT License](LICENSE).

Written by Bastien Chevreux and several versions of Claude Opus (4.5 to 5.6).
