# Rule scan log

The [rule scan](../.github/workflows/rule-scan.yml) runs every day. It checks the rules in `skills/erl-zen/references/` against new OTP releases and the official docs, and a second review approves each edit before it reaches `main`. Newest run first.

