# How ccd2 Works

You do not need this page to use ccd2. It is for those who want to know what happens on their
computer, what is protected, and what they can change.

## The Idea

Imagine that you hire a contractor. You do not know them yet, so you do not give them the key to
your house. You give them a room of their own:

| In the picture | In ccd2 | What it means |
|---|---|---|
| The contractor | The **agent**, Claude Code | Does the work |
| The room | A **container** | A small Linux system, separate from yours. It is made new for each start and thrown away at the end |
| The toolbox in the room | The **profile** | The programs the agent can use, such as Python or git |
| The one folder on the table | The **project** | The only one of your folders that you hand over |
| The doorman with a list | The **firewall** | Lets the agent reach only the internet addresses on the list |

The contractor can work in the room without asking you about each step. That is the point: you
decide once what is in the room, and not a hundred times whether a command is harmless.

The program that provides the rooms is [podman](https://podman.io). It is free, and the easy install
sets it up. On Windows and macOS, podman runs the containers in a small virtual Linux computer, the
*podman machine*. ccd2 starts it when needed.

## What Happens When

1. **`ccd init ~/projects/myapp`** creates the project home: a folder with the settings,
   `ccd2.conf`, and in it a folder `myapp` for the project.

2. **`ccd ~/projects/myapp`** starts the work:

   1. It reads `ccd2.conf`.
   2. If the profile was never used, or has changed, ccd2 builds its *image*. This is the template
      for the room, tools included. It takes several minutes, but only once.
   3. It starts a container from the image. The project appears there as `/workspace/myapp`.
   4. It turns the firewall on, if one is selected. Only then can the agent start.

3. **You work.** The agent changes the files in your project folder directly. You see each change at
   once in your own editor.

4. **You leave**, and the container is deleted. These things stay:

   - your project
   - the settings, login and past sessions of Claude Code
   - what is in `/persistent`, a folder in the container for all your projects

   Programs that were installed during the work are gone. That is on purpose: each start is clean.
   The full list is in [Mounts and Volumes](guide.md#mounts-and-volumes).

## What Is Protected

- **Your other files.** The agent does not see your documents, your mails or the files of other
  projects. They are not just locked, they are not in the container at all.
- **The settings of the room.** `ccd2.conf` stays outside. The agent cannot give itself more
  folders, another profile or another firewall for the next start.
- **The firewall.** The agent has no rights to change it or to turn it off.

## What Is Not Protected

- **The project.** The agent can change and delete everything in it, the git history included. Keep
  a copy somewhere else, for example on your git server.
- **What you run yourself.** A script that the agent wrote is not in the room any more when you
  start it on your computer. The same is true for git hooks and build files in the project. Look at
  the changes first.
- **Claude Code's own folder**, with its settings, your login and the past sessions. All your
  projects share it, so an agent can read there what was said in another project. On macOS and Linux
  it is `~/.claude`, the same folder that a Claude Code outside ccd2 uses, so a changed setting has
  an effect there too. On Windows, ccd2 has a separate folder.
- **What projects share.** `/persistent`, the Claude Code program and the download caches are the
  same for all projects. A change from one project reaches the others.
- **Folders you add.** The agent can read each folder that you add with `--mount`, and with `:rw`
  also change it. On macOS and Linux it can also read your `~/.gitconfig`.
- **Ports you open to your network.** With `ports=` or `--ports`, only your own computer can open
  the pages of the workspace. If you add `:lan`, others on your network may be able to open them
  too. Details are under `--ports` in [Commands and Options](guide.md#commands-and-options).

## Where Your Data Goes

The agent does not think on your computer. What it reads, such as code, logs and your messages, goes
to Anthropic, or to the AI service (*LLM gateway*) of your company. No firewall can prevent this,
because the agent would not work without it.

- Do not put anything into the project that must not leave your computer, such as passwords or
  customer data.
- Anthropic describes what it does with the data, depending on your plan:
  [Data usage](https://code.claude.com/docs/en/data-usage).

The firewall decides what else the agent can reach. The easy install selects the list `home`. It
allows, among others:

- Anthropic
- GitHub and npm, where most programs and libraries come from
- SSH connections to any computer

So `home` stops most connections, but it does not guarantee that your code cannot get out: an agent
could send it to GitHub, for example. If this matters more to you than comfort, use the list
`claude-only`. **Without a selected firewall, the agent can reach the whole internet.**

## What You Can Change

Put the settings into the project's `ccd2.conf`, one per line. They take effect at the next start.
You can also give most of them as an option, for example `ccd --ports 8000 ~/projects/myapp`.

| You want to | Write into `ccd2.conf` | More |
|---|---|---|
| Use other tools | `profile=python` | [What's Included](guide.md#whats-included) |
| Be strict: allow only Anthropic | `firewall=claude-only` | [Firewall](guide.md#firewall-optional) |
| Allow one more address, if a firewall is on | `firewall-allow=gitlab.com` | [Firewall](guide.md#firewall-optional) |
| Open a web page of the workspace in your browser | `ports=8000` | [Running Servers](guide.md#running-servers-next-to-claude) |
| Show the agent another folder, read-only | `mount=../shared-lib` | [Other Host Directories](guide.md#other-host-directories) |
| Have Claude Code ask before each command (`claude-minimal`) | `cmd=claude` | [Skipping Permission Prompts](../README.md#skipping-permission-prompts) |

For example, the list `home` does not contain the server for Python packages. To let the agent
install packages in a Python project:

```ini
profile=python
firewall-allow=pypi.org
firewall-allow=files.pythonhosted.org
```

If these settings are not enough, you can build your own toolbox: [Customising](customising.md).
