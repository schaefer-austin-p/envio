// The C ABI between qt/src/notify/mod.rs and qt/notify.cpp (#442): the
// structs, callback types and functions that cross it. Included by
// notify.cpp and by tests/notify/main.cpp, so the test is built against the
// same layout and signatures: a definition in notify.cpp that drifts from a
// declaration here fails to compile (one C-linkage name, one signature).
// Rust's mirror is `Card` and the `extern "C"` block in
// qt/src/notify/mod.rs; change both together.
#pragma once

// A UTF-8 slice.
struct Str {
    const char* ptr;
    int len;
};

struct Card {
    Str tag;
    Str appName;
    Str icon;
    Str summary;
    Str body;
    Str category;
    Str desktopEntry;
    Str imagePath;
    unsigned int replacesId;
    unsigned int generation;
    unsigned char urgency;
};

using ReplyFn = void (*)(const char* tag, int tag_len, unsigned int id, unsigned int generation);
using CardFn = void (*)(unsigned int id);
using TokenFn = void (*)(unsigned int id, const char* token, int token_len);
using CapsFn = void (*)(int answer, unsigned int generation);
using OwnerFn = void (*)(bool hadOwner);

extern "C" {
bool envio_bus_has_service(const char* name, int len);
void envio_notify_init(ReplyFn onReply, CardFn onClosed, CardFn onClicked, TokenFn onToken,
                       CapsFn onCaps, OwnerFn onOwner);
void envio_notify_query_caps(unsigned int generation);
void envio_notify_send(const Card* card);
void envio_activate_window(const char* token, int tokenLen);
}
