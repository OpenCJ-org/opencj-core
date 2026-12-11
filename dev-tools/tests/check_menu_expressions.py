"""Reject runtime menu expressions the client evaluator cannot run.

Reads Unlinker output (every .menu file under the given folder) and parses each
`visible when (...)` and `exp ... (...)` expression the way the client evaluates
it (_ui_expressions.asm: an operator stack and an operand stack). A linked
expression can be balanced and still fail every frame in game, printing
"Error: Invalid operation - missing parameter inside function or parenthesis" or
"Error: stray operands in expression":

- The client has no unary minus. A minus with nothing before it works only at the
  very start of an expression, as stock menus write `(- 64)`. Anywhere else it
  takes the operand before it: `dvarInt("x") == - 1` subtracts 1 from the dvar
  and leaves `==` without a right side. Write `(0 - 1)`.
- Every binary operator needs an operand on both sides, and two operands with no
  operator between them are stray.

It checks the expression grammar only, not what an expression means at runtime.
"""

import argparse
from pathlib import Path
import re
import sys

EXPRESSION_LINE = re.compile(
    r"^\s*(?:visible\s+when|exp\s+(?:text|material|rect\s+[XYWH]|forecolor\s+A))\s*(\(.*\))\s*;?\s*$",
    re.IGNORECASE)
TOKEN = re.compile(r'\s*(?:(?P<string>"(?:\\.|[^"\\])*")|(?P<number>\d+\.\d*|\.\d+|\d+)'
                   r'|(?P<name>[A-Za-z_][A-Za-z0-9_]*)'
                   r'|(?P<operator>&&|\|\||==|!=|<=|>=|<<|>>|[-+*/%<>&|!~(),]))')
BINARY_OPERATORS = {"*", "/", "%", "+", "-", "<", "<=", ">", ">=", "==", "!=", "&&", "||", "&", "|",
                    "<<", ">>"}
PREFIX_OPERATORS = {"!", "~"}
# Functions that read a named value; called with no argument they have nothing to read.
NEEDS_ARGUMENT = {"dvarint", "dvarstring", "dvarbool", "dvarfloat", "localvarint", "localvarstring",
                  "localvarbool", "localvarfloat", "menuisopen", "int", "float", "string"}


class ExpressionError(ValueError):
    pass


def tokenize(expression):
    tokens = []
    position = 0
    while position < len(expression):
        if expression[position:].strip() == "":
            break
        match = TOKEN.match(expression, position)
        if not match or match.end() == position:
            raise ExpressionError(f"unexpected character {expression[position:].strip()[:1]!r}")
        kind = match.lastgroup
        tokens.append((kind, match.group(kind)))
        position = match.end()
    return tokens


class Parser:
    def __init__(self, tokens):
        self.tokens = tokens
        self.position = 0

    def peek(self):
        if self.position < len(self.tokens):
            return self.tokens[self.position]
        return (None, None)

    def take(self):
        token = self.peek()
        self.position += 1
        return token

    def only_open_parentheses_before(self):
        return all(token == ("operator", "(") for token in self.tokens[:self.position])

    def expression(self):
        self.operand()
        while True:
            kind, value = self.peek()
            if kind != "operator" or value not in BINARY_OPERATORS:
                return
            self.take()
            if self.peek() == ("operator", "-"):
                raise ExpressionError(
                    f"minus after {value!r} is not a negative number in the client; write (0 - n)")
            self.operand(after=value)

    def operand(self, after=None):
        kind, value = self.peek()
        if kind is None or (kind == "operator" and value in (")", ",")):
            where = f"after {after!r}" if after else "here"
            raise ExpressionError(f"missing operand {where}")
        if kind == "operator" and value == "-":
            if not self.only_open_parentheses_before():
                raise ExpressionError("minus with no operand before it is not a negative number "
                                      "in the client; write (0 - n)")
            self.take()
            self.operand(after="-")
        elif kind == "operator" and value in PREFIX_OPERATORS:
            self.take()
            self.operand(after=value)
        elif kind == "operator" and value == "(":
            self.take()
            self.expression()
            self.expect(")")
        elif kind in ("number", "string"):
            self.take()
        elif kind == "name":
            self.take()
            if self.peek() != ("operator", "("):
                raise ExpressionError(f"{value!r} is not a function call")
            self.take()
            if self.peek() == ("operator", ")"):
                if value.lower() in NEEDS_ARGUMENT:
                    raise ExpressionError(f"{value}() needs an argument")
                self.take()
            else:
                self.expression()
                while self.peek() == ("operator", ","):
                    self.take()
                    self.expression()
                self.expect(")")
        else:
            raise ExpressionError(f"{value!r} cannot start an operand")
        following_kind, following_value = self.peek()
        if following_kind in ("number", "string", "name") or \
                (following_kind, following_value) == ("operator", "("):
            raise ExpressionError(f"stray operand {following_value!r}: two operands without an operator")

    def expect(self, value):
        kind, found = self.take()
        if (kind, found) != ("operator", value):
            raise ExpressionError(f"expected {value!r}, found {found!r}")


def check_expression(expression):
    """Raise ExpressionError when the client could not evaluate the expression."""
    parser = Parser(tokenize(expression))
    parser.expression()
    if parser.peek()[0] is not None:
        raise ExpressionError(f"unexpected {parser.peek()[1]!r} after the expression")


def check_dump(dump_root):
    problems = []
    checked = 0
    for path in sorted(Path(dump_root).rglob("*.menu")):
        for line_number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
            match = EXPRESSION_LINE.match(line)
            if not match:
                continue
            checked += 1
            try:
                check_expression(match.group(1))
            except ExpressionError as error:
                problems.append(f"{path.relative_to(dump_root)}:{line_number}: {error}: {line.strip()}")
    return checked, problems


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("dump_root", type=Path, help="Unlinker output folder")
    options = parser.parse_args()
    checked, problems = check_dump(options.dump_root)
    for problem in problems:
        print(problem)
    if checked == 0:
        print("No linked menu expressions were found")
        return 1
    if problems:
        print(f"{len(problems)} of {checked} linked menu expressions fail in the client evaluator.")
        return 1
    print(f"Checked {checked} linked menu expressions; all can be evaluated.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
