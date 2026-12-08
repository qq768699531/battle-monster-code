import unittest

from check_control_flow import gd_violations, python_violations


class ControlFlowChecks(unittest.TestCase):
    def test_gdscript_syntax_and_scopes(self):
        source = """\
func outer():
	for x: int in [1]:
		match x:
			1:
				if true:
					if true:
						pass
	var f = func():
		if true:
			if true:
				if true:
					pass
	var text = "one if two else three"
	var value = 1 if true else 2
"""
        self.assertEqual(gd_violations(source), [("nesting", 6), ("ternary", 14)])

    def test_python_elif_and_nested_functions(self):
        source = """\
def outer():
    if True:
        for item in []:
            while item:
                if item:
                    pass
    elif False:
        pass
    def inner():
        if True:
            if True:
                if True:
                    pass
    text = "x if y else z"
    value = 1 if True else 2
"""
        self.assertEqual(
            python_violations(source, "example.py"),
            [("nesting", 5), ("ternary", 15)],
        )

    def test_elif_is_not_a_nested_branch(self):
        source = """\
def f():
    if True:
        pass
    elif False:
        for item in []:
            while item:
                pass
"""
        self.assertEqual(python_violations(source, "example.py"), [])

    def test_python_else_contains_a_new_if(self):
        source = """\
def f():
    if True:
        pass
    else:
        if True:
            for item in []:
                while item:
                    pass
"""
        self.assertEqual(python_violations(source, "example.py"), [("nesting", 7)])


if __name__ == "__main__":
    unittest.main()
