#include <efi.h>
#include <efilib.h>

EFI_STATUS
efi_main(EFI_HANDLE image_handle, EFI_SYSTEM_TABLE *system_table) {
    InitializeLib(image_handle, system_table);
    uefi_call_wrapper(system_table->ConOut->ClearScreen, 1,
                      system_table->ConOut);
    Print(L"Welcome to WaffleOS BootLoader!\r\n");

    for (;;) {
        __asm__ __volatile__("hlt");
    }
}
