# SQL Buddy: developer documentation

This file is for the next developer. `README.md` covers features, download and licence. This file covers how the code works, how to run it, and what is known to be broken.

It describes version 1.3.3 at commit `4f1cfd0` (May 2013). Line numbers refer to that commit.

## How far to trust this document

It was written by reading the source code. **The application was never run**, because PHP, MySQL and a browser were not available.

- Statements without a mark come from reading the code.
- **[Not checked]** marks something that could not be confirmed. Test it before you rely on it.
- **[Tested]** marks the one thing that was executed: the SQL splitting pattern, in an equivalent Perl version.

Section 11 lists everything that still needs checking.

## 1. The most important facts

1. **It does not run on PHP 7 or later.** It needs PHP 5 with the old `mysql` extension. See section 9.
2. **Do not use its SQL export as a backup.** Exports can lose data without a warning. See section 8.
3. **Do not expose it to the internet.** See section 10.
4. **There are no automated tests.** Every change has to be checked by hand. See section 7.

## 2. Requirements

| Item | What the code needs |
|---|---|
| PHP for MySQL | PHP 5.x with the `mysql` extension (not `mysqli`). The README says 4.3+, and a separate PHP 4 database class exists. |
| PHP for SQLite | PHP 5.3 or older with the `sqlite` extension, because the code calls `sqlite_libversion()`. **[Not checked]** whether SQLite 3 files can be opened: the code chooses the driver from the version that this old extension reports (`Sql.php:43-67`). |
| MySQL | The README says 4+. The code has separate paths for versions before 4.1 and before 5.0. |
| Optional | `zlib` (compressed output) and `curl` (update check). |
| Browser | Cookies and JavaScript. The front end uses MooTools 1.2.0 from 2008. **[Not checked]** whether it works in current browsers. |

There is no build step, package manager or dependency to install.

## 3. Running it locally

**[Not checked]** These commands were never run. Run them from the project root.

```bash
docker network create sb
docker run -d --name sbdb --network sb -e MYSQL_ROOT_PASSWORD=secret mariadb:10.3
docker run -d --name sbweb --network sb -p 127.0.0.1:8080:80 \
  -v "$PWD/src":/var/www/html:ro php:5.6-apache
docker exec sbweb docker-php-ext-install mysql
docker restart sbweb
```

Open <http://localhost:8080>. Log in with host `sbdb`, user `root`, password `secret`.

- These versions no longer receive security fixes. Use test data only.
- Exporting to a file needs a writable folder `src/exports/`. It does not exist in the repository, and the read-only mount above prevents writing to it.

To install on a web server, copy the contents of `src/` to a folder the server can reach. Keep this file and the rest of the repository outside that folder.

### Settings in `src/config.php`

| Setting | Default | Meaning |
|---|---|---|
| `DefaultAdapter` | `mysql` | `mysql` or `sqlite` |
| `DefaultHost`, `DefaultUser` | `localhost`, `root` | Values already filled in on the login form |
| `DefaultPass` | not set | If set to a non-empty value, everyone who opens the page is logged in automatically |
| `DefaultDatabase` | not set | The same, for an SQLite file |
| `EnableUpdateCheck` | `true` | Every load of the home page contacts `sqlbuddy.com` over plain HTTP. Set it to `false`. **[Not checked]** whether that address still belongs to the project. |
| `RowsPerPage` | `100` | Rows per page on the Browse tab |
| `EnableGzip` | `true` | Compresses output. Turn it off if pages do not load properly. |

## 4. How it works

### The path of a request

1. `index.php` checks the login and prints the page frame, including a list of all databases and tables as JavaScript data.
2. `js/core.js` creates one global object, `sb`. It holds the current page, database, table, tab and sort order.
3. Clicking a tab sends a background request to a PHP file such as `browse.php`. That file returns a piece of HTML.
4. `finishTabLoad()` in `js/helpers.js` puts the HTML into the page, then calls `runJavascriptContent()`.
5. The current state is also stored in the URL after `#`, so reload and bookmarks work. `sb` checks it every 75 ms.

Every background request carries these URL parameters: `ajaxRequest`, `requestKey`, and `db` and `table` when they are set.

### Shared setup: `functions.php`

Almost every PHP page includes this file. In order, it:

1. starts the session and loads `config.php`, the type lists and the database class
2. chooses the language and theme from the cookies `sb_lang` and `sb_theme`
3. reconnects to the database with the login stored in the session
4. sets the global variables that pages use: `$conn`, `$db`, `$table`, `$requestKey`, `$charsetList`, `$collationList`

`$db` and `$table` are already escaped at that point. `loginCheck()` sends visitors without a login to `login.php`.

### Login and permissions

There are no application users. People log in with a database account, and the name and password are stored in the PHP session. What someone may do is decided only by the permissions of that database account.

### Database layer: `includes/class/Sql.php`

The class `SQL` hides the differences between the drivers. Two properties matter:

- `adapter`: `mysql` or `sqlite`
- `method`: the driver in use, which is `mysql`, `sqlite` or `pdo`. PDO is only used for SQLite.

Things to know before you use it:

- `query()` returns `false` on an error, and the message comes from `error()`.
- With PDO, `query()` does not notice errors that happen during execution.
- With PDO, `rowCount()` reads all rows, so you must run the query again afterwards.
- With PDO, `isResultSet()` is true even for an empty result.
- `describeTable()` returns a result set for MySQL but an array for SQLite.
- `affectedRows()` passes the wrong argument for MySQL, so affected row counts are shown as 0 or not at all. **[Not checked]** in a running system.

`Sql-php4.php` is a copy for PHP 4 without PDO. A fix in one file is not applied to the other.

## 5. Where to find things

All paths are inside `src/`.

| File | Purpose |
|---|---|
| `index.php`, `login.php`, `logout.php` | Page frame, login, logout |
| `home.php` | Start page: version, language, theme, new database |
| `dboverview.php` | Tables of one database, new table |
| `browse.php`, `query.php` | Browse a table, run SQL |
| `includes/browse.php` | Prints the result grid for both pages above |
| `structure.php`, `editcolumn.php` | Columns and indexes, edit a column |
| `insert.php`, `edit.php` | Add rows, edit rows |
| `users.php`, `edituser.php` | MySQL accounts and permissions |
| `import.php`, `export.php` | Import form, export form and export code |
| `includes/types.php` | Lists of column types, including which are binary |
| `includes/class/GetTextReader.php` | Reads translation files |
| `serve.php` | Compresses CSS and JavaScript. Nothing in the code refers to it any more. |
| `js/core.js` | `sb` object, requests, windows, keyboard shortcuts |
| `js/helpers.js` | Everything that buttons and links call |
| `js/movement.js` | Dragging windows and resizing columns |
| `css/`, `themes/`, `images/`, `locale/` | Styles, two themes, icons, translations |

Files that receive background requests:

| File | Receives | Returns |
|---|---|---|
| `ajaxquery.php` | `query`, optional `silent` | First value of the first row, or nothing |
| `ajaxcreatetable.php` | `query` | Nothing, or the error message |
| `ajaxsaveedit.php` | Row values, `queryPart` and `form` in the URL | JSON with `formupdate` and `errormess` |
| `ajaxsavecolumnedit.php` | `runQuery`, `form` in the URL | The same JSON |
| `ajaxsaveuseredit.php` | Permissions, `user` and `form` in the URL | The same JSON |
| `ajaxfulltext.php` | `query` | HTML with all values of one row |
| `ajaximportfile.php` | Uploaded file | A small page for the hidden frame in `import.php` |

The JSON is assembled by hand. An error message that contains a double quote or a line break makes it invalid.

## 6. Common changes

**Change JavaScript or CSS.** Increase `VERSION_NUMBER` in `functions.php`. It is added to the file addresses, so browsers fetch the new version.

**Add a tab.**

1. Create `newpage.php`. Start with `include "functions.php";` and `loginCheck();`.
2. Call `$conn->selectDB($db)` if the page works on a database.
3. Register the tab in `Page()` in `js/core.js` with `addTab()`. The address must end in `.php`.
4. Any `<script>` in the returned HTML needs `authkey="<?php echo $requestKey; ?>"`. Without it, the script is silently ignored.
5. The page can be loaded while an older copy of the tab is still open. Set `clearPanesOnLoad = true` in JavaScript when other tabs have become out of date.

**Add a text or translation.**

- In PHP, wrap text in `__("...")`, or `__p("one", "many", $count)` for plurals.
- In JavaScript, use `gettext("...")` and also add the text to the list in `outputPage()` in `functions.php`.
- Files in `locale/` end in `.pot`, but they use the project's own format (`msgid: "..."`). Standard gettext tools may not read them. **[Not checked]**
- A new language needs a file in `locale/` and an entry in `$langList` in `functions.php`. `lt_LT.pot` exists but has no entry, so Lithuanian cannot be selected.

**Add a theme.** Create `themes/<name>/css/main.css` and `ie.css`, then add the name to `$themeList` in `functions.php`. The default theme, `bittersweet`, is set in both `functions.php` and `switchTheme()` in `js/helpers.js`.

**Add a column type.** Edit `includes/types.php`. Binary types must also be added to `$binaryDTs`.

## 7. Checking a change by hand

Use a test database. At minimum, check the following:

- [ ] Log in with a correct and a wrong password, then log out
- [ ] Create, rename, empty and drop a table; create and drop a database
- [ ] Browse a table with more than 100 rows: paging, sorting, column resizing
- [ ] Insert, edit and delete rows. Include `NULL`, empty text, quotes, semicolons, backslashes, non-English letters and binary data
- [ ] Do the same in a table with a primary key of two columns
- [ ] Edit a column that has a default value, and one with `auto_increment`
- [ ] Run several SQL statements at once, and one with an error
- [ ] Export as SQL and CSV, import into an empty database, and compare the data
- [ ] Add, edit and delete a MySQL user
- [ ] Switch language and theme

## 8. Known problems

### Data can be lost or changed

| Where | Problem |
|---|---|
| `export.php:336-341`, `391-393`, `459` | `NULL` is exported as an empty string, in SQL and in CSV. |
| `export.php:306`, `371` | The list of column types is not cleared between tables. When several tables are exported, binary data in later tables can be written in the wrong form. |
| `export.php:250-251` | Unique keys lose their names. |
| `export.php` | Foreign keys, triggers, procedures, column comments and other table options are not exported. Views are not handled separately from tables. |
| `functions.php:485` | SQL is split into statements by one pattern. **[Tested]** It splits wrongly at semicolons inside double quotes, backticks and procedure bodies, and it damages statements with a value that ends in a backslash. The export writes such values, so exported files may not import correctly. |
| `ajaximportfile.php:85-94` | Import continues after an error and has no transaction. A file can be imported only partly. |
| `ajaxsaveedit.php:62` | `binary(n)` and `varbinary(n)` columns are not recognised as binary, although `edit.php` shows them as hexadecimal. Saving such a row can store the hexadecimal text instead of the data. |
| `ajaxsaveedit.php:64` | When a row is saved, every empty field becomes `NULL` if the column allows it, even if you did not touch it. |
| `editcolumn.php`, `saveColumnEdit()` | The form does not include `auto_increment`, comments or collation. Saving a column can remove them. |
| `ajaxsaveuseredit.php:104-113` | Global permissions are removed before the new ones are set. If the second step fails, the user is left without them. |

### Features that do not work or are limited

- Rows can only be edited or deleted in tables with a primary key.
- Edited rows are found by a text condition that travels through the browser. Special characters in key values can break it, or make it match another row.
- Many requests in `js/helpers.js` send SQL without encoding it, so some special characters in names or values break the request.
- **SQLite:** saving changes to an existing row cannot work, because the list of changes is only built for MySQL (`ajaxsaveedit.php:58-72`).
- **SQLite:** CSV import cannot work, because it treats the array from `describeTable()` as a result set (`ajaximportfile.php:50-56`).
- **SQLite:** primary keys are only found if the table definition says `primary key` in lower case.
- CSV import only reads values in double quotes, with one record per line.
- Import on MySQL is expected to report 0 statements even when it succeeds (see `affectedRows()` in section 4).
- SQL exports are built completely in memory. Large databases may exceed the PHP memory limit.

## 9. Moving to a current PHP version

All of these steps are needed. Fixing only the first error reveals the next one.

| Where | Problem | Change |
|---|---|---|
| `functions.php:167` | `get_magic_quotes_gpc()` was removed in PHP 8 | Delete the block |
| `includes/class/Sql.php` | The `mysql_*` functions were removed in PHP 7 | Rewrite with `mysqli` |
| `Sql.php:26`, `GetTextReader.php:21` | PHP 8 ignores constructors named after the class | Rename to `__construct` |
| `functions.php:487`, `export.php:136` | `""` is used as an array, which is fatal since PHP 7.1 | Start with `array()` |
| `users.php:65` | `sizeof()` of a missing value is fatal in PHP 8 | Default to `array()` |
| `functions.php:465`, `edit.php:89` and `126`, others | Passing `NULL` to text functions gives warnings since PHP 8.1 | Convert to `""` first |
| `Sql.php:43`, `54`, `386` | `sqlite_libversion()` and `split()` no longer exist | Use PDO only, and `preg_split()` |

**[Not checked]** This list comes from searching the code. A PHP 8 syntax check and a full manual test may find more.

Notes for the `mysqli` rewrite:

- Since PHP 8.1, `mysqli` throws exceptions by default. This code expects `false`.
- `mysqli` does not accept `host:port` in the host name. Split it first.
- `mysql_result()` has no direct replacement.
- `mysqli` is the easier first step. The existing PDO code was written for SQLite and does not work for MySQL without changes (see section 4).
- If the constructor is not renamed, PHP 8 treats every login as successful, although no database connection exists.

If the database server is MySQL 8, user management also needs `CREATE USER` and `ALTER USER`, because the old statements were removed (`users.php:86` and `101`, `ajaxsaveuseredit.php:116`).

## 10. Security

This tool gives full access to a database, and its protections date from 2008. Treat it as unsafe outside a trusted network.

| Area | Weakness | Direction for a fix |
|---|---|---|
| Request verification | The check that a request comes from the application itself is incomplete (`validateRequest()` in `functions.php`). | Require a random token on every request that changes something. Set the `SameSite` attribute on the session cookie. |
| Output | Many values from the database and from requests are printed without escaping, in PHP and in JavaScript. | Escape all output for the place where it appears. |
| Building SQL | Many statements are assembled from request values, and some of those values are not escaped. | Use prepared statements for values and a list of allowed names for tables and columns. |
| Login | There is no limit on attempts, and visitors can choose the database host. | Limit attempts and allow only configured hosts. |
| Sessions | The database password is stored unencrypted in the session, and the session ID is not renewed at login. | Renew the ID at login, use secure cookie settings, and protect the session storage. |
| Exported files | Files are written to a folder that the web server can publish. | Send exports as a download, or store them outside the web folder. |
| Connections | The application does not enforce HTTPS, and the update check uses plain HTTP. | Require HTTPS and turn off the update check. |
| Old software | The PHP version it needs no longer receives security fixes. | Complete section 9. |

Until this is fixed:

- limit access to a VPN or a local machine, with an additional login in front of it
- leave `DefaultPass` and `DefaultDatabase` unset
- log in with a database account that has only the permissions it needs

This is not a complete security review. **[Not checked]** There may be further weaknesses.

## 11. What still needs checking

- [ ] Whether the application starts at all, with the commands in section 3 or in any other way
- [ ] Which MySQL and MariaDB versions work with it
- [ ] Whether SQLite works at all, and with which file versions
- [ ] Whether the front end works in current browsers
- [ ] Every problem in section 8, in a running system. They were found by reading, except the one marked [Tested]
- [ ] How PHP itself behaves with the SQL splitting pattern, including on very large files
- [ ] Whether the list in section 9 is complete
- [ ] Whether the 47 translations are complete and correct
- [ ] Whether the links in the application and in `README.md` still work (`sqlbuddy.com`, the download, the help forum)

## 12. Should you keep it?

There have been no commits since May 2013. If you only need a tool to manage a database, a maintained one such as Adminer or phpMyAdmin is the safer choice.

If you keep this one, a sensible order is: the PHP upgrade (section 9), the data loss problems (section 8), then security (section 10). Keep it off the internet until all three are done.
