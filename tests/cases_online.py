"""Online-flow cases for tests/run_tests.py:  python tests/run_tests.py online

These cases do not fit the runner's "one --no-auth server + N bots" shape: they
start the real lobby backend, which spawns ticket-authenticated dedicated servers
itself (see tests/online_helper.py). A case with a "runner" callable is executed by
that callable instead of run_case(); it returns (ok, lines) like run_case does.
The step lines are printed live by the helper, so nothing is repeated afterwards.
"""
import run_tests
import online_helper

_original_run_case = run_tests.run_case


def _run_case(name: str, case: dict):
    runner = case.get("runner")
    if runner is None:
        return _original_run_case(name, case)
    print(f"{name}:", flush=True)
    ok, _lines = runner()
    return ok, []


run_tests.run_case = _run_case
run_tests.CASES["online_flow"] = {"no_server": True, "bots": [], "runner": online_helper.run_flow}
run_tests.CASES["online_matchmaking"] = {"no_server": True, "bots": [], "runner": online_helper.run_matchmaking}
