// The C ABI between qt/src/notify/mod.rs and qt/notify.cpp (#442): the
// structs and callback types that cross it. Included by notify.cpp and by
// tests/notify/main.cpp, so the test is built against the same layout.
// Rust's mirror is `Card` in qt/src/notify/mod.rs; change both together.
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
