# profilelint

A read-only PowerShell tool for checking the top level of a Windows user profile.
It includes hidden entries and does not recurse into folders or follow child links.

From the repository in Windows PowerShell, run

```powershell
.\profilelint
```

The default view hides recognized entries. Use `-All` to include them or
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
