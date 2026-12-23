# Windhawk mod symbols

Small, per-build address caches for Windhawk mods that hook Chromium-based x64
apps. Every build has its own debug ID, so a cache only helps the exact build
it was made from.

## Supported apps

| App | PDB source | Builds cached | Context menu hooks | PiP hooks |
| --- | --- | --- | --- | --- |
| Chrome | Google | Stable | 91 of 104 | 61 of 62 |
| Chromium | Snapshot archive | One snapshot per stable milestone | 90 of 104 | 62 of 62 |
| Electron | Electron | Newest release of the latest three majors | 53 to 57 of 104 | 55 to 58 of 62 |
| Edge | Microsoft | Stable | 90 of 106 | 60 of 62 |
| Brave | Brave | Stable | 93 of 108 | 60 of 62 |
| Dia | None found | None | - | - |
| Vivaldi | None found | None | - | - |
| Opera | None found | None | - | - |
| Helium | None found | None | - | - |

The numbers are the names resolved in recent builds. Some names are
alternatives for older or newer versions, so a full match isn't expected.
Electron has no browser page menu, tabs, bookmarks or extension toolbar, so
only the shared menu styling hooks resolve there. The mods themselves only load
into the processes listed in their `@include`.

No public PDBs were found for Dia, Vivaldi, Opera and Helium, and addresses can't be derived
without one. Their definitions exist so that a cache can be generated if you
have a matching PDB; the workflow skips them. Mods for these browsers can't
resolve symbols from this repository until such a cache is added.

## Using a cache

Pass the app's directory to Windhawk's `HookSymbols`. Windhawk checks its
local cache first, then appends `pdb_<GUID><age>.txt` to the URL. Each file
contains names and relative addresses, including empty entries for unavailable
optional symbols. Never reuse offsets from a different build.

```cpp
WH_HOOK_SYMBOLS_OPTIONS options{};
options.optionsSize = sizeof(options);
options.noUndecoratedSymbols = TRUE;
options.onlineCacheUrl =
    L"https://raw.githubusercontent.com/DanRotaru/windhawk-mods-symbols/master/cache/chrome/";
options.symbolServer = L"https://chromium-browser-symsrv.commondatastorage.googleapis.com";
```

For another app, use its `cache/<app>/` directory and the symbol server from its
`app.json`.

Both Chrome mods automatically fall back to Chromium's official symbol server
if the local and GitHub caches cannot resolve the symbols. The full PDB can
take several gigabytes. Windhawk caches resolved addresses locally.

Keep write access to this
repository restricted because the mods use these offsets inside the app.

## Publishing

The [workflow](.github/workflows/symbols.yml) runs after a push to `master`
that changes the generator, app definitions, tests or workflow, and daily at
05:23 and 17:23 UTC. It requires a public repository with GitHub Actions
enabled and permission for the workflow token to push to `master`. It commits
only generated cache files. Each app runs in its own job, so one app's failure
doesn't block the others, and a final job commits all results. Under **Actions → Update Windhawk symbols → Run
workflow**, leave the app blank for all apps or enter one name, such as `chrome`. Force a rebuild
to replace an existing complete cache.

For each app, the runner obtains the official binary, reads its debug ID, and
skips complete cache files. For a missing or incomplete build it fetches the
PDB in a temporary directory, checks the identity using Visual Studio DIA,
and validates each address against the module's sections. Missing required
symbols or ambiguous matches fail generation and preserve the previous file.
Older cache files may cover only a subset of the mods. The scheduled job
updates the builds listed in the table only.

### Electron

Apps ship `electron.exe` under their own name, such as `Notion.exe`. Windhawk
looks up the cache by debug ID and ignores the module name in the header, so
one cache serves every app that uses the unmodified official build. The mod
must pass the main executable's module to `HookSymbols`. Apps on another
Electron version need their own cache:

```powershell
./scripts/prepare-symbols.ps1 -App electron -ModulePath 'C:\path\to\App.exe' -Download
```

Apps with a custom Electron build, such as Visual Studio Code, aren't on
Electron's symbol server.

### Chromium

The scheduled job uses the snapshot closest to the current stable milestone's
branch point. Generate any other official snapshot with its revision:

```powershell
$build = ./apps/chromium/install.ps1 -Revision 1739871
./scripts/prepare-symbols.ps1 -App chromium -ModulePath $build.ModulePath -PdbUrl $build.PdbUrl -Download
```

## Local development

Use PowerShell 7.2+ on Windows with Visual Studio's x64 C++ tools and DIA SDK.
From the repository root run the following commands as needed.

```powershell
# Run the small offline fixture test.
./tests/test.ps1

# Refresh the lists after changing either mod's hook table.
./scripts/import-hooks.ps1 -App chrome -ModsRoot D:\projects\windhawk-mods

# Check the installed build and use a local PDB if generation is needed.
./scripts/prepare-symbols.ps1 -App chrome

# Allow a temporary multi-GB PDB download for a specific build.
./scripts/prepare-symbols.ps1 -App chrome -ModulePath 'C:\path\to\chrome.dll' -Download
```

Commit changes to the lists in `apps/chrome` when a mod changes. These snapshots
let CI work independently of the mods repository. The default PDB root is
`%ProgramData%\Windhawk\Engine\Symbols`. Override it with `-PdbRoot` pointing
to a symbol store containing `<pdb-name>\<GUID><age>\<pdb-name>`. Use `-Force`
to regenerate a complete entry. The generator leaves existing PDBs intact.

## Adding another app

1. Create `apps/<app>/app.json` using [Chrome](apps/chrome/app.json) as the
   example. Specify one x64 module, PDB filename, HTTPS symbol server, installed
   path pattern and a mapping from mod IDs to C++ hook table names. Use a
   separate directory for each module. Set `server` to `null` if the vendor
   publishes no PDBs. The optional `minCoverage` (0 to 1, default 0.7) is the
   share of names that must resolve.
2. Provide `<mod-id>.txt` for each mod. Run the importer for the supported
   literal `SYMBOL_HOOK` format or write the list manually. Review inferred
   kinds. Each line has a requirement (`required` or `optional`), a lookup kind
   (`public` for public functions, `private` for private functions or `data` for
   public data), then the exact case-sensitive symbol name, separated by spaces.
   The importer supports alternative names for optional hooks only.
3. If the runner needs the app, provide an `install.ps1` that obtains and
   verifies its binary. It may return objects with a `ModulePath`, and a
   `PdbUrl` (a PDB or a zip containing it) to override the server; each one is
   processed. Otherwise the installed build is used. The workflow discovers app directories automatically.
   The server must serve a PDB at `<server>/<pdb-name>/<GUID><age>/<pdb-name>`.
4. Generate and review the cache. Point the consuming mod at
   `cache/<app>/` on the raw GitHub host.
