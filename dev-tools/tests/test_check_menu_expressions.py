"""Unit tests for check_menu_expressions.py: linked expressions the client evaluator
can and cannot run, in the form Unlinker writes them."""

from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_menu_expressions import ExpressionError, check_dump, check_expression  # noqa: E402


class ExpressionGrammarTest(unittest.TestCase):
    def test_expressions_the_client_runs(self):
        for expression in (
            '(dvarint("opencj_js_s0") >= 90 && dvarint("opencj_js_s0") < 100)',
            '(dvarint("opencj_js_s0") == (0 - 1))',
            '(dvarstring("opencj_js_strafes") + dvarstring("opencj_js_eff") + "% efficient")',
            '(dvarint("x") && (!ui_active() || menuisopen("scoreboard")) && !dvarint("y"))',
            '(1)',
            '(- 64)',
            '((- 107) - ((float(milliseconds() % 60000) / 60000) * (854)))',
            '(- 58 * ((int(tablelookup("mp/rankTable.csv", 0, stat(252), 2)) - stat(2301))))',
            '(36 + (dvarint("ocj_ch_tab") > 0) * (39 + 47 * dvarint("ocj_ch_tab")))',
        ):
            with self.subTest(expression=expression):
                check_expression(expression)

    def test_expressions_that_spam_the_console(self):
        for expression, reason in (
            ('(dvarint("opencj_js_s0") == - 1)', "minus after '=='"),
            ('(dvarint("x") + (- 5))', "no operand before it"),
            ('(dvarstring("a") "b")', "stray operand"),
            ('(dvarint("a") ==)', "missing operand"),
            ('(dvarint("a") == 1', "expected ')'"),
            ('(dvarint() == 1)', "needs an argument"),
            ('(opencj == 1)', "not a function call"),
            ('(1) (2)', "stray operand"),
            ('(!dvarstring("opencj_guide_visual") != "")', "You cannot ! a 'String'"),
            ('(dvarint("a") && !"text")', "You cannot ! a 'String'"),
        ):
            with self.subTest(expression=expression):
                with self.assertRaises(ExpressionError) as raised:
                    check_expression(expression)
                self.assertIn(reason, str(raised.exception))

    def test_group_lost_after_not_in_own_menus(self):
        # The menu source !(dvarInt("ready") == 1) links as !dvarint("ready") == 1.
        expression = '(!dvarint("opencj_guide_ready") == 1)'
        with self.assertRaises(ExpressionError) as raised:
            check_expression(expression, first_party=True)
        self.assertIn("drops the parentheses", str(raised.exception))
        # IW's stock menus write this on purpose, on numbers.
        check_expression('(!dvarint("player_unlockweapons") != 0)')
        check_expression('(!dvarint("ocj_shop_busy") && dvarint("x") == 1)', first_party=True)

    def test_dump_treats_opencj_menus_as_first_party(self):
        with tempfile.TemporaryDirectory() as folder:
            menus = Path(folder) / "ui_mp" / "scriptmenus"
            menus.mkdir(parents=True)
            line = '            visible                     when(!dvarint("a") == 1);\n'
            (menus / "opencj_panel.menu").write_text(line)
            (menus / "popup_unlock.menu").write_text(line)
            checked, problems = check_dump(Path(folder))
            self.assertEqual(checked, 2)
            self.assertEqual(len(problems), 1)
            self.assertIn("opencj_panel.menu:1: ", problems[0])

    def test_dump_reports_file_and_line(self):
        with tempfile.TemporaryDirectory() as folder:
            menu = Path(folder) / "ui_mp" / "panel.menu"
            menu.parent.mkdir()
            menu.write_text(
                '            visible                     when(dvarint("ok") >= 90);\n'
                '            exp text                    (dvarstring("ok"));\n'
                '            visible                     1\n'
                '            visible                     when(dvarint("bad") == - 1);\n')
            checked, problems = check_dump(Path(folder))
            self.assertEqual(checked, 3)
            self.assertEqual(len(problems), 1)
            self.assertTrue(problems[0].startswith("ui_mp/panel.menu:4: "), problems[0])


if __name__ == "__main__":
    unittest.main()
