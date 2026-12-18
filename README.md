# profilelint

A read-only PowerShell tool for checking the top level of a Windows user profile.
It includes hidden entries and does not recurse into folders or follow child links.

From the repository in Windows PowerShell, run

```powershell
.\profilelint
```

The default view shows application rules marked `Movable` or `Review`.
Use `-All` for every entry, including links and unknown names, or
`-Explain .ssh` to see advice and a reference for an existing entry.
Run `.\profilelint -Help` for all options.

- **OK** means the name or compatibility junction matches a rule.
- **Review** means the location needs a closer look.
- **Movable** means the application supports a configurable location. Check its current settings first.
- **Unknown** means there is no matching rule. Keep the entry until you identify it.

Rules combine [Windows Known Folders](https://learn.microsoft.com/en-us/windows/win32/shell/knownfolderid)
with application defaults and conventions such as `projects` and `src`.
A name match cannot verify a folder's contents. If the Windows `fsutil` output
is unavailable or localized, compatibility junctions may stay under Review.

## Automation

```powershell
.\profilelint -Object | Where-Object Status -eq Review
.\profilelint -Json
.\profilelint -Path 'C:\Users\Example' -All
```

Both data formats include all entries. Review names before sharing a report.

## Add an application rule

Open the repository root in VS Code to get field suggestions and validation
for `rules/*.json` from the [local JSON Schema](schemas/rule.schema.json).
The scanner independently checks fields and rejects duplicate name and kind
pairs across files. No editor extension or schema download is required.

Create a UTF-8 file under `rules/` for each application. Start with
[rules/cargo.json](rules/cargo.json). Each file holds a JSON array with one
object per top-level entry.

- `name` matches an exact file or folder name, ignoring case. Both dot-prefixed and visible names work.
- `kind` is `File` or `Directory`.
- `status` is `OK`, `Review` or `Movable`.
- `advice` explains what to check. The scanner displays it as plain text.
- `reference` points to supporting documentation.

Each name and kind pair must be unique. Built-in checks for links, Windows
profile files and standard folders take priority. Unmatched entries remain
Unknown. Test with `.\profilelint -Path <test-folder> -All`.
