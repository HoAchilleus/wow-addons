"""Reads the Lua that WoW writes for saved variables (and the addon's
generated data files) into Python values.

Only the parts of Lua those files use: assignments of tables, strings,
numbers, booleans and nil, with `-- comments`. Tables come back as dicts;
`as_list()` turns ones keyed 1..n into lists.

    values = parse_file(Path("WTF/.../SavedVariables/Profiteer.lua"))
    db = values["ProfiteerDB"]
"""
from __future__ import annotations

import re
from pathlib import Path
from typing import Any

__all__ = ["LuaError", "parse", "parse_file", "as_list"]


class LuaError(ValueError):
    pass


_NUMBER = re.compile(r"-?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?")
_NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
_TARGET = re.compile(r"^([A-Za-z_][A-Za-z0-9_.]*)\s*=\s*", re.M)
_ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "a": "\a", "b": "\b", "f": "\f", "v": "\v",
            "\\": "\\", '"': '"', "'": "'", "\n": "\n"}


class _Parser:
    def __init__(self, text: str, pos: int = 0):
        self.text, self.pos = text, pos

    def error(self, message: str) -> LuaError:
        line = self.text.count("\n", 0, self.pos) + 1
        return LuaError(f"line {line}: {message}")

    def skip(self) -> None:
        """Skips whitespace and comments."""
        text = self.text
        while self.pos < len(text):
            ch = text[self.pos]
            if ch in " \t\r\n":
                self.pos += 1
            elif text.startswith("--", self.pos):
                end = text.find("\n", self.pos)
                self.pos = len(text) if end < 0 else end + 1
            else:
                break

    def peek(self) -> str:
        self.skip()
        return self.text[self.pos:self.pos + 1]

    def expect(self, ch: str) -> None:
        if self.peek() != ch:
            raise self.error(f"expected {ch!r}")
        self.pos += 1

    def value(self) -> Any:
        ch = self.peek()
        if ch == "{":
            return self.table()
        if ch in "\"'":
            return self.string()
        number = _NUMBER.match(self.text, self.pos)
        if number:
            self.pos = number.end()
            text = number.group()
            return float(text) if any(c in text for c in ".eE") else int(text)
        name = _NAME.match(self.text, self.pos)
        if name and name.group() in ("true", "false", "nil"):
            self.pos = name.end()
            return {"true": True, "false": False, "nil": None}[name.group()]
        raise self.error(f"unexpected {self.text[self.pos:self.pos + 20]!r}")

    def string(self) -> str:
        quote = self.text[self.pos]
        self.pos += 1
        out = []
        text = self.text
        while True:
            if self.pos >= len(text):
                raise self.error("unfinished string")
            ch = text[self.pos]
            if ch == quote:
                self.pos += 1
                return "".join(out)
            if ch == "\\":
                nxt = text[self.pos + 1:self.pos + 2]
                if nxt.isdigit():
                    digits = re.match(r"\d{1,3}", text[self.pos + 1:]).group()
                    out.append(chr(int(digits)))
                    self.pos += 1 + len(digits)
                else:
                    out.append(_ESCAPES.get(nxt, nxt))
                    self.pos += 2
            else:
                out.append(ch)
                self.pos += 1

    def table(self) -> dict:
        self.expect("{")
        result: dict = {}
        index = 1
        while True:
            ch = self.peek()
            if ch == "}":
                self.pos += 1
                return result
            if ch == "[":
                self.pos += 1
                key = self.value()
                self.expect("]")
                self.expect("=")
                result[key] = self.value()
            else:
                name = _NAME.match(self.text, self.pos)
                after = name and self.text[name.end():].lstrip()
                if name and after.startswith("=") and not after.startswith("=="):
                    self.pos = name.end()
                    self.expect("=")
                    result[name.group()] = self.value()
                else:
                    result[index] = self.value()
                    index += 1
            if self.peek() in (",", ";"):
                self.pos += 1


def parse(text: str) -> dict[str, Any]:
    """Every `name = value` assignment at the start of a line, by name
    (`ns.Data.Recipes = {...}` gives "ns.Data.Recipes"). Lines that aren't
    plain assignments of values (`local _, ns = ...`) are skipped."""
    values: dict[str, Any] = {}
    pos = 0
    while True:
        match = _TARGET.search(text, pos)
        if not match:
            return values
        parser = _Parser(text, match.end())
        try:
            values[match.group(1)] = parser.value()
            pos = parser.pos
        except LuaError:
            pos = match.end()


def parse_file(path: Path) -> dict[str, Any]:
    return parse(path.read_text(encoding="utf-8", errors="replace"))


def as_list(table: Any) -> list:
    """A table keyed 1..n as a list, in order; anything else unchanged."""
    if isinstance(table, dict) and all(isinstance(k, int) for k in table):
        return [table[k] for k in sorted(table)]
    return table
