#define NOMINMAX
#include <windows.h>
#include <dia2.h>
#include <diacreate.h>
#include <wrl/client.h>
#include <iostream>
#include <string>

using Microsoft::WRL::ComPtr;

void Check(HRESULT hr) {
    if (FAILED(hr)) {
        std::cerr << "DIA failed: 0x" << std::hex << hr << "\n";
        exit(1);
    }
}

int wmain(int argc, wchar_t** argv) {
    if (argc != 5) return 1;
    Check(CoInitialize(nullptr));
    ComPtr<IDiaDataSource> source;
    Check(NoRegCoCreate(argv[1], __uuidof(DiaSource), IID_PPV_ARGS(&source)));
    GUID guid;
    Check(CLSIDFromString(argv[3], &guid));
    Check(source->loadAndValidateDataFromPdb(argv[2], &guid, 0, _wtoi(argv[4])));
    ComPtr<IDiaSession> session;
    Check(source->openSession(&session));
    ComPtr<IDiaSymbol> global;
    Check(session->get_globalScope(&global));

    std::wstring name;
    while (std::getline(std::wcin, name)) {
        ComPtr<IDiaEnumSymbols> matches;
        const auto separator = name.find(L' ');
        if (separator == std::wstring::npos) return 1;
        const auto tag = name.substr(0, separator) == L"private"
                             ? SymTagFunction : SymTagPublicSymbol;
        name.erase(0, separator + 1);
        Check(global->findChildren(tag, name.c_str(), nsCaseSensitive, &matches));
        ComPtr<IDiaSymbol> symbol;
        ULONG fetched;
        DWORD rva = 0;
        while (true) {
            Check(matches->Next(1, &symbol, &fetched));
            if (!fetched) break;
            DWORD address = 0;
            if (symbol->get_relativeVirtualAddress(&address) != S_OK) return 1;
            if (!address || (rva && rva != address)) {
                std::wcerr << L"Ambiguous address for " << name << L"\n";
                return 1;
            }
            rva = address;
        }
        std::wcout << name << L"#";
        if (rva) std::wcout << rva;
        std::wcout << std::endl;
    }
}
