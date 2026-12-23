# Walkthrough: a Space Invaders-like game, developed on Windows

A small project example, start to finish, on a Windows machine. The same principles apply when you
work on macOS, which has an [easy install](../macos.md#easy-install) of its own, or on Linux, which
has [one too](../linux.md#easy-install).

We will have our AI develop a groundbreaking game in the style of "Space Invaders", which you
will be able to play in any browser. And that in roughly 10 minutes and for approximately 2
Dollars (give or take).

## Preliminaries: getting the needed machinery on our computer

### Installing ccd2

We will use `C:\tools\ccd2` as the path where to install CCD2.

1. Unpack the archive and move it to `C:\tools\ccd2` so that there is a
   `C:\tools\ccd2\README.md`.
2. Open a PowerShell as terminal: in the Windows search bar, type "PowerShell" and Windows
   should show you "Windows PowerShell App" as top result. Click on that, and a window opens.
   (For the pros among you: a shell with normal user rights, not with Administrator rights.)
   In that window type `cd C:\tools\ccd2`

If you are on a personal computer (e.g. at home):

3. Type `.\homewindows_easyinstall.cmd`

If you are on a corporate laptop of, e.g., ACME Corp., and the archive contains a file looking
suspiciously like `acme_easyinstall.cmd` because colleagues made sure to bundle some needed
configuration ready to use for you, then:

3. Type `.\acme_easyinstall.cmd`

If this is your very first installation of CCD2, then there are a few installation procedures
going on. Follow the instructions on the screen. Because Windows needs something called "WSL2"
from Microsoft, two things will be needed from you:

- You will need to give the Microsoft installer an OK to install software. This can be as easy
  as clicking an OK button (e.g. often on private machines at home), or as complicated as you
  needing to supply an Administrator password (often seen in corporate or company
  environments).
- After the installation of WSL2, you will be asked to reboot your computer. Do that, then
  repeat steps 2 and 3 above.

The machine will continue to install a few things and, at the end, tell you it finished and ask
you to close the current terminal. Do that.

With that, the CCD2 installation is finished and you do not need to worry about it anymore.

Note: subsequent installations of CCD2 (e.g. when a new version comes out) will be much faster
as WSL2 and the rest of the machinery is already installed. And you also won't need the
Administrator rights.

### Setting up additional machinery for a web project

This, too, will need to run only once.

1. Open a PowerShell.
2. Type `ccd fetch --profile web playwright`
   The first time, this builds the container for web projects before it downloads the browser
   that Claude Code will use to test its work, so give it several minutes. You can follow along
   the output (it's usually boring though); the most important thing is that it does not show
   that any error happened.

We're done and can forget about this step.

## The fun part: developing our game

### Setting up the directory we want our game to appear in

1. Create a directory, e.g., `C:\projects\SpaceInvaders` (if you skip this, the next step
   creates it for you).

2. Open a PowerShell, then type `cd C:\projects\SpaceInvaders` and then
   `ccd init --profile web .` (note the dot at the end). You should see something like this:

   ```text
   PS C:\projects\SpaceInvaders> ccd init --profile web .
   Created project home C:\projects\SpaceInvaders (profile web).
   Put the project into C:\projects\SpaceInvaders\SpaceInvaders, then run: ccd .
   ```

   `C:\projects\SpaceInvaders` is now the *project home*, and the game will be developed in the
   subdirectory `C:\projects\SpaceInvaders\SpaceInvaders`: that is the only directory of your
   computer the AI will see. As we do not have any existing project yet which we would like to
   put under CCD2 tutelage, we're done with step 2.

3. Start the development container: in that very same directory we were in, type `ccd .`
   Note that, in a corporate environment, you will then be asked to enter your *authentication
   token* or *authentication key*. This is something you need to find out for yourself.

4. After a few seconds (or, when started for the first time, maybe a minute or two), you will
   see the following appear:

   ```text
   [powerlevel10k] fetching gitstatusd .. [ok]
    ccd2-spaceinvaders > SpaceInvaders >
   ```

5. To make life a bit easier, the CCD2 web profile comes with a small helper that adds a few
   files to our project directory. Simply type `ccd2-web-init` and a few lines appear that tell
   you some files were copied into your directory. (For the pros: two Markdown files which tell
   Claude Code what environment it is operating in and which tech stack it has. Additionally,
   a hook is added that allows Claude Code to check its own work during development. All this is
   just an example to get you going: in your own projects, you would write such files yourself.) It
   also suggests installing a TypeScript plugin for Claude Code: nice to have, but not needed for
   this demo.

6. Here, simply type `ccy` to start Claude Code in a mode (YOLO: You Only Live Once) which
   allows it to perform fully autonomously. Which, for us, is absolutely acceptable as running
   CCD2 means we develop things in "a computer within a computer": the agent could make a mess of
   our project directory, but the rest of your files it does not even see. (For the pros: the
   exact list is in [What Is Not Protected](../how-it-works.md#what-is-not-protected).)

7. Note: the very first time you start Claude Code, you might see a few questions: whether you
   trust that directory (yes, it's our project directory), and whether you are aware you
   started Claude Code in the "dangerously skip permissions mode" (which is the official name
   for what I called YOLO); here too, the answer should be yes.

8. The very first time you start Claude Code as a private user with a subscription, you will
   need to log in to connect this Claude Code to your subscription. For that, in Claude Code,
   type `/login` and then follow the instructions on screen. In a corporate environment with
   something that is called an "LLM gateway", you will probably not need this as the nice
   colleagues who prepared the configuration will have taken appropriate steps to get you
   connected.

The next two steps tell the AI how "intelligent" it should be. For that, we need to tell it
what *model* it should use and how much *effort* it should put into its thinking.

1. In Claude Code, type `/model` and a menu appears in which you will see a few to a lot of
   models. Use the cursor keys up/down to choose a model which is called "Opus 5.5".
2. In Claude Code, type `/effort`, then use the cursor keys left/right to choose "high".

### The really fun part: having Claude Code develop our game

1. Turn on something which is called the *planning mode*: in Claude Code, type `/plan`

2. Tell Claude Code what to do. For our example, just use the following prompt:

   ```text
   Create a single page HTML file with which I can play "Nebula Raiders", a Space Invaders
   like game, on a modern browser. Take all decisions yourself.
   ```

3. After maybe a minute or so, in which Claude Code analyses your request and looks around in
   what kind of environment it is, it will present you with a *plan*, ask you whether this is
   what you want, and give you three choices. As we are here in a "trust me, bro" situation
   (I'll explain in a bit), just select choice #1, which is called "**Yes, and switch to BYPASS
   PERMISSIONS (no further prompts) for this session**", and that will send Claude Code off to
   the races.

Now it's time for you to fetch a coffee and lean back. While Claude Code is doing something
(feel free to read along what it does), I
will explain the "trust me, bro" situation. You might think "oh dear, that was a mighty short
prompt to create something as fun and complex as a Space Invaders game. Is that enough?" The
short answer: yes. Current frontier AI models (end of 2026) have enough knowledge of the world
to know what Space Invaders is, how the game looks, what the game mechanics are, etc. For
other, more novel projects, you will certainly need to describe in more detail what you want to
have, but today is not that day.

4. After some 10 minutes (sometimes more, sometimes less) it will be finished. Feel free to read
   what it tells you. For me, it told the following:

```text
● I made an original game in the Space Invaders style called Nebula Raiders, not a copy of Space Invaders itself. The
  gameplay is the classic kind: a formation of aliens marches side to side, drops lower at each edge and speeds up as
  you shoot them down. Your ship sits at the bottom, behind cover that gets worn away, and a bonus ship sometimes
  crosses the top. The name, pixel art, colours and sound effects are all my own.

  Your file: /workspace/SpaceInvaders/dist/nebula-raiders.html (19 KB). It's one self-contained HTML file with all the
  code inside it and nothing to download. You can double-click it to open it in any modern browser, no server needed.

  Controls
  - ← → or A D to move
  - Space to fire (one shot on screen at a time)
  - Enter to start or play again
  - P or Esc to pause
  - M to turn sound on or off (all sounds are generated in the browser, with no audio files)
  - On touch screens, on-screen Left / Fire / Right buttons appear, and you tap the screen to start.

  How it plays
  - Enemies: the formation is 5 rows of 11, with three alien types worth 30, 20 and 10 points.
  - Danger: the aliens drop bombs. If the formation reaches your ship, the game ends at once.
  - Cover: four asteroids shield you, and both your shots and their bombs chip pieces off them.
  - Bonus ship: a comet crosses the top now and then and is worth 50 to 300 points.
  - Lives and waves: you get 3 lives plus one extra at 10,000 points. Each new wave starts lower and moves faster.
  - High score: it's saved in your browser.

  Testing
  - All checks pass: type checking, formatting, linting, 26 automated tests of the game rules, and 3 tests in a real
    browser.
  - The browser tests play the game (start, shoot an alien, pause). One also opens the finished file straight from disk
    to confirm it works on its own and loads nothing from the internet.
  - I looked at screenshots of the title screen and a game in progress, and both draw correctly.

  The game is written as a small TypeScript project that builds into that single file. Run pnpm build to rebuild it, or
  pnpm dev to play while editing, at port 5173. One note: this container couldn't download the newest test browser, so I
  pinned the browser-testing tool (Playwright) to version 1.64.0, which matches the browser already installed here.

✻ Crunched for 9m 23s · done 10:14 PM
```

Looking through it, you will see Claude Code implemented quite a number of things. In my case it
even thought about adding buttons for touch screens.

It also gives you one crucial piece of information: where the HTML file with our game is. It is
called (somewhat unsurprisingly) `nebula-raiders.html` and, here, sits in the directory `dist`
of the project directory `/workspace/SpaceInvaders`, which is what the container calls
`C:\projects\SpaceInvaders\SpaceInvaders`.

### The really, really fun part: playing our game

On the Windows side, open a File Explorer and navigate to the directory
`C:\projects\SpaceInvaders\SpaceInvaders\dist` (or wherever Claude Code told you the file is:
`/workspace/SpaceInvaders/...` in its message is `C:\projects\SpaceInvaders\SpaceInvaders\...`
on Windows). The one we are looking for is `nebula-raiders.html`. Double-click on it, and your
browser opens with the game, which you can play.

## Some background explanations

Getting good quality results from a coding agent usually needs a bit of preparation. In this
example it was done (somewhat magically) by the `ccd2-web-init` command, which pre-populated our
directory with two Markdown files which told Claude Code what kind of frameworks and tools it
could use to make the development as high quality as possible.

If you are a developer, feel free to read through `.claude/ccd2-web.md`. It is not some CCD2 magic,
but an example of what you will want to write for your own projects.

Your job as a developer now shifts from doing all the nitty-gritty coding to defining the
environment a coding agent has, what rules it should follow, what the general architecture of a
project looks like, how it can check its work, etc.

Then, in more elaborate projects, you probably want to write PRDs (product requirements
documents) which Claude Code can use as input for its planning.

The work shifts, but in my eyes the fun stays ... and the challenges get even more complex.

In that sense ... have a lot of fun!
