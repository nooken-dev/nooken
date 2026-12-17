#pragma once

#include "InputCoreTypes.h"

namespace Bay::LinuxKeys
{
// Linux Unreal reports printable keys through its character map. Most of its
// other keys are SDL scancodes. The compositor expects the same key numbers
// as island/desktop/feeds.gd and translates them to evdev on the Linux seat.
struct FSymbol
{
    int Code, Plain, Shifted;
};

inline constexpr FSymbol Symbols[] = {
    {48, '0', ')'},   {49, '1', '!'},  {50, '2', '@'},   {51, '3', '#'},  {52, '4', '$'},  {53, '5', '%'},
    {54, '6', '^'},   {55, '7', '&'},  {56, '8', '*'},   {57, '9', '('},  {186, ';', ':'}, {187, '=', '+'},
    {188, ',', '<'},  {189, '-', '_'}, {190, '.', '>'},  {191, '/', '?'}, {192, '`', '~'}, {219, '[', '{'},
    {220, '\\', '|'}, {221, ']', '}'}, {222, '\'', '"'},
};

inline int VirtualKey(const FKey& Key, int Printable)
{
    if (Printable >= 'a' && Printable <= 'z') return Printable - 'a' + 'A';
    if (Printable >= 'A' && Printable <= 'Z') return Printable;
    if (Printable == ' ') return 32;
    if (Printable)
        for (const auto& Symbol : Symbols)
            if (Printable == Symbol.Plain || Printable == Symbol.Shifted) return Symbol.Code;

    static const TMap<FKey, int> Special = {
        {EKeys::BackSpace, 8},    {EKeys::Tab, 9},         {EKeys::Enter, 13},        {EKeys::CapsLock, 20},
        {EKeys::Escape, 27},      {EKeys::PageUp, 33},     {EKeys::PageDown, 34},     {EKeys::End, 35},
        {EKeys::Home, 36},        {EKeys::Left, 37},       {EKeys::Up, 38},           {EKeys::Right, 39},
        {EKeys::Down, 40},        {EKeys::Insert, 45},     {EKeys::Delete, 46},       {EKeys::NumPadZero, 96},
        {EKeys::NumPadOne, 97},   {EKeys::NumPadTwo, 98},  {EKeys::NumPadThree, 99},  {EKeys::NumPadFour, 100},
        {EKeys::NumPadFive, 101}, {EKeys::NumPadSix, 102}, {EKeys::NumPadSeven, 103}, {EKeys::NumPadEight, 104},
        {EKeys::NumPadNine, 105}, {EKeys::Multiply, 106},  {EKeys::Add, 107},         {EKeys::Subtract, 109},
        {EKeys::Decimal, 110},    {EKeys::Divide, 111},    {EKeys::NumLock, 144},     {EKeys::F1, 112},
        {EKeys::F2, 113},         {EKeys::F3, 114},        {EKeys::F4, 115},          {EKeys::F5, 116},
        {EKeys::F6, 117},         {EKeys::F7, 118},        {EKeys::F8, 119},          {EKeys::F9, 120},
        {EKeys::F10, 121},        {EKeys::F11, 122},       {EKeys::F12, 123},
    };
    return Special.FindRef(Key);
}

inline int Character(int Code, bool Shift, bool CapsLock)
{
    if (Code >= 'A' && Code <= 'Z') return Shift != CapsLock ? Code : Code - 'A' + 'a';
    if (Code == 8 || Code == 9 || Code == 13 || Code == 32) return Code;
    if (Code >= 96 && Code <= 105) return Code - 96 + '0';
    constexpr int KeypadOperators[] = {'*', '+', 0, '-', '.', '/'};
    if (Code >= 106 && Code <= 111) return KeypadOperators[Code - 106];
    for (const auto& Symbol : Symbols)
        if (Code == Symbol.Code) return Shift ? Symbol.Shifted : Symbol.Plain;
    return 0;
}
} // namespace Bay::LinuxKeys
