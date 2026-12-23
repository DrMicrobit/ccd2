# Walkthrough: Understand Old Code, and Check What You Are Told

An old tool stopped working after a move to a new server. Its author is gone, and the documentation
is one short page. You let an agent read the code, ask it what is wrong, and have the missing
documentation written. And you learn how far you can trust the answers.

![SQL Buddy: a list of databases on the left, a table with two customers on the right](images/sql-buddy.png)

The tool is [SQL Buddy](https://github.com/calvinlough/sqlbuddy), a web page to manage MySQL
databases, written in PHP and JavaScript. The last change is from 2013. It stands for the internal
tool that you inherited: take your own code instead, if you like.

This page continues [Your First Project](../../README.md#your-first-project) in the README, with the
same first question.

- **You need**: ccd2, installed as shown in the [README](../../README.md#install-it), access to
  Claude Code, and git to fetch the code. You do not need to know PHP.
- **Time**: the agent worked for less than 5 minutes in total. Reading and checking its answers
  takes you longer.
- **Cost**: Claude Code showed 3.00 dollars for everything on this page. With a Claude plan, this
  counts towards the limits of your plan instead.

All output on this page comes from one real run on Linux, on 22 December 2026, with Claude Code
2.1.356 and the model Opus 5.6. `...` marks what was left out. Your agent will write something a
little different.

## Who Does What

| Who | Does what |
|---|---|
| **You** | Ask, doubt, check, decide |
| **The agent**, Claude Code | Reads the code, explains it, writes the documentation |
| **ccd2** | Gives the agent a closed-off workspace, with git and a firewall |

There is no *project setup* here, that is, no rules and scripts for the agent. For questions about
code, you do not need any. When the agent is to change code, it is worth the work: see the
[walkthrough with the browser game](web-game.md).

## 1. Get the Code

Open a terminal, create a project home and put the code into it:

| macOS, Linux | Windows |
|---|---|
| `ccd init ~/projects/sqlbuddy` | `ccd init C:\projects\sqlbuddy` |
| `git clone https://github.com/calvinlough/sqlbuddy.git ~/projects/sqlbuddy/sqlbuddy` | `git clone https://github.com/calvinlough/sqlbuddy.git C:\projects\sqlbuddy\sqlbuddy` |

From here on, the page shows the paths of macOS and Linux.

**Before you do this with your own code**: what the agent reads goes to Anthropic, or to the AI
service of your company. Check that this is allowed, and look for passwords in the files first. Old
code often has some. More in [Where Your Data Goes](../how-it-works.md#where-your-data-goes).

## 2. Ask for an Overview

```bash
ccd ~/projects/sqlbuddy
```

**What ccd2 does**: it makes a new container, shows it only the project folder, turns the firewall
on, and starts Claude Code. Without another choice you get the profile `claude-minimal`: Claude
Code, git and little else.

```text
Project dir      : /home/node/projects/sqlbuddy/sqlbuddy (at /workspace/sqlbuddy)
Profile          : claude-minimal
...
Firewall on: home: Anthropic, npm, GitHub, VS Code, SSH; 355 addresses/ranges on TCP 22,443; DNS: resolver
```

Claude Code asks whether you trust the folder. The arrow is on "No, exit", so choose "Yes, I trust
this folder". Then ask the question from the README:

```text
Explain this project to me: what it does, how it is built, and how to run it. Then list the
five parts that are most likely to cause trouble, and say why. Do not change any files.
```

After a minute and a half, the answer begins with what matters most:

```text
● SQL Buddy is a web-based database admin tool, similar to phpMyAdmin but smaller. It can't run on PHP 7 or
  later, and its SQL exports can silently lose data, so don't rely on them as backups.

  I read the main code paths, but PHP, MySQL and Docker aren't installed here, so I haven't run the app. I
  changed no project files.
```

Do not skip the second paragraph. It says what the answer is built on: the agent has **only read**
the code. That is right, as `claude-minimal` has no PHP.

An explanation of the parts follows, a way to run the tool, and the five risks. These are their
first lines:

```text
  1. The database layer relies on removed PHP features (includes/class/Sql.php:71, functions.php:167).
...
  2. SQL export can silently lose or alter data (export.php:336-341).
...
  3. SQL is split into statements by one regular expression (functions.php:485). The query tab, SQL import and
     row deletion all use it. I ran an equivalent of it in Perl:
...
  4. Security is weak for a tool with this much power.
...
  5. Row editing and deletion depend on hand-built WHERE text (includes/browse.php:284-306, edit.php:30,
     ajaxsaveedit.php:61-82).
```

We leave out the details of number 4, as old copies of SQL Buddy may still be online.

You did not ask about exports, and a user of the tool would never notice: an export looks fine until
you need it. Such finds are the reason to ask for risks, and not only for an explanation.

## 3. Doubt One Answer

`export.php:336` means line 336 of the file `export.php`. A claim with a line number can be checked,
so choose one that would matter to you and ask for the proof:

```text
You say that exports write NULL values as empty strings. Show me the lines that prove this.
```

*NULL* is how a database says "nothing is known here", for example a missing phone number. That is
not the same as an empty text.

```text
  336:  $currentData = $dataRow[$columnList[$i]];
...
  341:      $outputBuffer .= "'" . $conn->escapeString($currentData) . "'";
...
  The result is ''. A row with id 5 and no phone number is exported as:

  ('5', '')      -- what it writes
  ('5', NULL)    -- what it should write
```

Open the file in your own editor and look at these lines. You do not have to understand all of them.
Are they there, and do they fit the explanation? The answer also says how to be sure:

```text
  This comes from reading the code, not from running an export. To check it yourself, export a small table
  containing a NULL and look for '' in the output.
```

We did that, and the agent was right. What else came out is in
[Where the Agent Was Wrong](#where-the-agent-was-wrong).

## 4. Ask Why It No Longer Works

Describe what you see, as you would to a colleague. Do not add your own theory: an agent likes to
agree with you.

```text
This tool stopped working when we moved it to a new server with a current PHP. Why? What would
have to change?
```

In less than a minute:

```text
● It stopped because it was written for PHP 4 and 5, and it calls functions that PHP has since removed. To run
  on a current PHP, it needs a new MySQL connection layer plus a handful of small fixes. Changing server
  settings won't bring those functions back.
...
  - PHP 8: a blank page or a 500 error on almost every page, before the login form appears. The log should say
    Call to undefined function get_magic_quotes_gpc() at functions.php:167.
  - PHP 7: the login form appears, but submitting it fails with Call to undefined function mysql_connect() at
    includes/class/Sql.php:71.
```

This is a good answer, because it can be proved wrong: it names the message that you must find in
the log of your server. If another one is there, the answer is wrong. We tried both versions of PHP,
and the messages are the same, with the same line numbers.

A table with seven places to change follows, then three ways to go on:

```text
  1. Switch to Adminer or phpMyAdmin. I recommend this if you just need a working admin tool. Porting SQL
     Buddy won't fix its security or export problems.
  2. Port it, if you specifically want this tool. The work is mostly in one file, but there are no tests, so
     every screen needs checking by hand.
  3. Run it in a PHP 5.6 container as a short-term stopgap. Keep it off the internet, because PHP 5.6 no
     longer gets security fixes.
```

The decision is yours. The agent does not know who uses the tool, and for what.

## 5. Let It Write the Documentation

The agent now knows the code better than anybody in your team. Have it written down:

```text
Write the documentation that is missing, for the next developer, as one file DOCUMENTATION.md. Mark
what you could not check. Describe security problems in general terms, without examples of attacks.
Do not change any other file.
```

Each sentence has a purpose: who will read it, what is uncertain, what does not belong into a file
that many people can open, and what must stay as it is.

Two minutes later the file was there, 281 lines long. This is
[our result](sample-results/old-code/DOCUMENTATION.md), as the agent wrote it. It begins with its
own limits:

```text
- Statements without a mark come from reading the code.
- **[Not checked]** marks something that could not be confirmed. Test it before you rely on it.
- **[Tested]** marks the one thing that was executed: the SQL splitting pattern, in an equivalent Perl version.
```

The last but one section is a list of what still needs checking. Without our second sentence, all of
this might have sounded equally certain.

While writing, the agent read files that it had left out before, and found more:

```text
  - Binary data: saving a row with a binary(n) or varbinary(n) column can replace the data with its
    hexadecimal text.
  - Empty fields: saving a row turns every empty field into NULL where the column allows it, even fields you
    didn't touch.
```

So the first answer was not complete, although it did not look like that. For code that matters, ask
again: `Which files have you not read yet?`

## 6. See What Changed, and Leave

You asked the agent twice not to change other files. That is a request, not a lock: it may write to
everything in the project. So look. A line that begins with `!` runs a command yourself, without
leaving Claude Code:

```text
! git status
```

```text
     Untracked files:
       (use "git add <file>..." to include in what will be committed)
             DOCUMENTATION.md
```

Only the new file is there. Type `/exit` to leave. The container is deleted; the documentation and
the conversation stay.

**A setting to change**: the list `home` also lets the agent reach GitHub and some other places. To
read code, it needs none of them. For code that you want to keep close, write this into `ccd2.conf`
in the project home:

```ini
firewall=claude-only
```

At the next start, two addresses are left instead of 355:

```text
Firewall on: claude-only: Anthropic API; 2 addresses/ranges on TCP 443; DNS: resolver
```

The code still goes to Anthropic, as the agent cannot work without that. To continue your
conversation, start the workspace again, type `/resume` and choose it from the list.

## Where the Agent Was Wrong

We compared the answers with the code. We also ran SQL Buddy with an old PHP and a small test
database, which the agent could not do. Most of it was right: the line numbers in the documentation,
the messages of PHP 7 and 8, and the lost data. This was not:

| The agent | What we saw |
|---|---|
| If you export several tables, binary data "can be written in the wrong form" | With such a table in second place, the export was **completely empty**, without any error message |
| A database may reject a row with a lost NULL | It rejected **all rows** of that table, as the export puts them into one command |
| First answer: rebuild the database part with PDO. Second answer: "mysqli is the easier first step" | It said openly that it had changed its mind. But whoever stops after the first answer does not know that |
| The documentation has a long list of known problems | A typing error is missing: `$this-conn` instead of `$this->conn` in `Sql.php`, line 322. It only matters for old SQLite files |

There is a pattern. The agent was good at finding *where* something is wrong. It was weaker at *how
bad* it is, because that only shows when the program runs.

Three habits help with every answer of this kind:

1. **Ask for the place**: file and line. Then look at the ones that matter.
2. **Ask what was not checked**, as in step 5, and what was not read.
3. **Try the most expensive claim** before you act on it. Here, that is one export of a test table.

## Behind the Scenes, for Developers

If you do not write software, you can skip this part.

### Ask PHP, Not the Agent

Reading was enough to find the cause. The proof takes one command, and you already have podman. Run
it in the project folder, on your own computer and not in the workspace:

```bash
podman run --rm --network none -v "${PWD}/src:/app:ro" docker.io/library/php:8.4-cli php /app/index.php
```

```text
Fatal error: Uncaught Error: Call to undefined function get_magic_quotes_gpc() in /app/functions.php:167
```

The old code runs in a container of its own, without a network, and cannot change the files. On a
Linux with SELinux, such as Fedora, add `--security-opt label=disable` after `--rm`.

### The Obvious Answer Is Only Half of It

"The `mysql_*` functions are gone since PHP 7" is what many developers would say at once. It is
true, but on PHP 8 the code does not even get there. The agent found both, and also this:

```text
  - Constructors: if you miss the rename on PHP 8, any password will appear to log in, but with no database
    connection behind it.
```

We removed only the first error and tried it with PHP 8.4: with a wrong password and a server that
does not exist, the tool let us in. Somebody who repairs one message after the other would now
believe that the login works. This is a good reason to ask for *all* places before you start.

### Run the Old Version

To repair a program, you must know how it behaved when it worked. The agent wrote commands for that,
with PHP 5.6 and an old database, and marked them "Not checked". They worked at the first attempt,
and the picture at the top is from there. They are in section 3 of
[its documentation](sample-results/old-code/DOCUMENTATION.md). Write `podman` instead of `docker`,
and `docker.io/library/` before the names `mariadb` and `php`. Use only test data: these versions no
longer get security updates.

With an old version that runs, you can write down what it does as automatic tests, and only then
change the code. That is the point where a project setup begins to pay off.

## Where to Go from Here

Try the same questions with code of your own. Begin with a project that you know well: there you
notice at once what is wrong, and you learn how much to believe.

Then see:

- [Walkthrough: a browser game](web-game.md): let the agent write code, with a plan,
  rules and tests
- [How ccd2 Works](../how-it-works.md): what is protected, what is not, and more settings
- [Firewall](../guide.md#firewall-optional): all details of the setting on this page
