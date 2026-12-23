# Windhawk mod symbols

Small, per-build address caches for Windhawk mods. The Chrome cache is shared
by **Chrome Context Menu Items** and **Chrome PiP Customizer**. It covers x64
Chrome Stable. Other channels work when their exact debug ID has a cache.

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
only generated cache files. Under **Actions → Update Windhawk symbols → Run
workflow**, leave the app blank for all apps or enter `chrome`. Force a rebuild
to replace an existing complete cache.

The Windows runner installs signed Chrome Stable, reads its debug ID, and
skips complete cache files. For a missing or incomplete build it fetches the
PDB in a temporary directory, checks the identity using Visual Studio DIA,
and validates each address against the module's sections. Missing required
symbols or ambiguous matches fail generation and preserve the previous file.
Older cache files may cover only a subset of the mods. The scheduled job
updates the installed build only.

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
   separate directory for each module.
2. Provide `<mod-id>.txt` for each mod. Run the importer for the supported
   literal `SYMBOL_HOOK` format or write the list manually. Review inferred
   kinds. Each line has a requirement (`required` or `optional`), a lookup kind
   (`public` for public functions, `private` for private functions or `data` for
   public data), then the exact case-sensitive symbol name, separated by spaces.
   The importer supports alternative names for optional hooks only.
3. If the runner needs the app, provide an `install.ps1` that obtains and
   verifies its binary. The workflow discovers app directories automatically.
   The server must serve a PDB at `<server>/<pdb-name>/<GUID><age>/<pdb-name>`.
4. Generate and review the cache. Point the consuming mod at
   `cache/<app>/` on the raw GitHub host.
