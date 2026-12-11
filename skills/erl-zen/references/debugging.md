# Debugging

Covers reading crashes and exit reasons, crash dumps, inspecting a live node (observer, recon), tracing, mailbox growth, binary leaks, scheduler load, supervisor restart loops, and working safely in a remote shell.
Read it when something crashes, hangs, grows in memory or runs slowly, before you change code to fix it.
Project conventions override these rules.

### DBG-01 Read the exit reason and the top of the stack trace first
- **Rule:** Start from the reason and the first stack frame, not from a guess. `{badmatch, V}` means a `=` match failed on `V`; `function_clause` means no clause accepted the arguments; `{case_clause, V}` means no branch matched `V`; `undef` means the module or function is missing or not exported (first frame names it); `badarg` means a bad argument to a BIF; `noproc` means the target process does not exist. From a `gen_server:call/3`, `{noproc, {gen_server, call, _}}` means the server is not running and `{timeout, {gen_server, call, _}}` means it did not reply in time.
- **Why:** The reason tells you which kind of mistake it is, and the first frame tells you where. Tail-call optimization removes frames, so a missing caller does not mean it was not involved.
- **Source:** [Errors and Error Handling](https://www.erlang.org/doc/system/errors.html) (Exit reasons, Stack trace)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```text
"It crashed with badmatch, so I wrapped the call in try ... catch _:_ -> ok."
```

GOOD:
```console
** exception error: no match of right hand side value {error,not_found}
     in function  shop_cart:add/2 (shop_cart.erl, line 41)
     in call from shop_web:handle/1 (shop_web.erl, line 17)
%% line 41 matched {ok, Item} = shop_db:find(Id): handle the {error, not_found} case there
```

### DBG-02 Open `erl_crash.dump` with `crashdump_viewer`
- **Rule:** When a node dies and leaves `erl_crash.dump` (in the working directory, or where `ERL_CRASH_DUMP` points), read the `Slogan:` line first, then open the file with `crashdump_viewer:start/0` or `crashdump_viewer:start("erl_crash.dump")` on a machine with a display. Look at the memory section and the processes with the longest message queues or the most memory.
- **Why:** The slogan names the cause (for example an allocation failure or `erlang:halt/1` with a text), and the viewer decodes the sections that are hard to read as text. Do not run the viewer on the production host: copy the dump and open it elsewhere.
- **Source:** [How to interpret the Erlang crash dumps](https://www.erlang.org/doc/apps/erts/crash_dump.html) (General information)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```bash
grep -i error erl_crash.dump | head      # searches megabytes; the cause is in the Slogan line
```

GOOD:
```console
$ head -n 3 erl_crash.dump
=erl_crash_dump:0.5
Mon Jan  1 10:00:00 2026
Slogan: eheap_alloc: Cannot allocate 4294967296 bytes of memory (of type "heap").
$ erl -eval 'crashdump_viewer:start("erl_crash.dump").'
```

### DBG-03 Inspect a live node with `observer`, or `observer_cli` in a terminal
- **Rule:** To look at a running node, start `observer` (`observer:start()`) and connect it to the node from the Nodes menu; run it from a separate node that matches the target's naming mode (`-sname` or `-name`) and cookie, so the observer does not load the system under inspection. Where there is no display, use `observer_cli` or the `recon` calls of DBG-04, if the repo already has them as dependencies.
- **Why:** Observer shows system load, memory, the application and supervision trees, ETS tables and processes sorted by memory or message queue, without a code change. `observer_cli` is a separate library that gives a similar view in a terminal; do not add it to a repo unasked.
- **Source:** [Observer](https://www.erlang.org/doc/apps/observer/observer_ug.html) (Introduction, Nodes menu)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```console
1> observer:start().     % started on the production node itself, over an ssh X session
```

GOOD:
```console
$ erl -sname observer -hidden -run observer
%% then: Nodes -> Connect Node -> app@host
```

### DBG-04 Find the culprit with `recon:proc_count/2`, `recon:bin_leak/1` and `recon:info/1`
- **Rule:** When the repo has `recon`, rank processes with `recon:proc_count(Attribute, N)` for an attribute such as `memory`, `message_queue_len` or `reductions`, then look at one process with `recon:info(Pid)`. Use `recon:bin_leak(N)` for binary leaks (DBG-07); it garbage-collects every process on the node, so run it once, off-peak or on a node you can afford to disturb. Do not add `recon` to a repo unasked.
- **Why:** These calls return a short, bounded answer from a live node, while `erlang:processes()` mapped over `process_info` is large and slow on a busy node. `recon:info/1` groups the data and leaves out the mailbox, so a huge queue is not copied into your shell.
- **Source:** [recon](https://ferd.github.io/recon/recon.html) (proc_count/2, bin_leak/1, info/1)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```console
1> [{P, process_info(P, memory)} || P <- processes()].   % every process, unsorted, on a big node
```

GOOD:
```console
1> recon:proc_count(memory, 5).
2> recon:proc_count(message_queue_len, 5).
3> recon:info(pid(0, 250, 0)).
```

### DBG-05 Trace production with `recon_trace` and a rate limit; use `dbg` only off production
- **Rule:** On a production node trace with `recon_trace:calls/2,3` and always give the limit: a count (`10`) or a rate (`{100, 1000}` = at most 100 messages per 1000 ms). Start with a narrow match on one function and widen it step by step. Stop with `recon_trace:clear/0`. Use `dbg` freely only on a development or test node.
- **Why:** An unbounded trace of a busy function can flood the shell and the node itself. `recon_trace` stops after the limit; `dbg` has no such cap, so `dbg:p(all, c)` on production can take the node down.
- **Source:** [recon_trace](https://ferd.github.io/recon/recon_trace.html) (calls/2,3)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```console
1> dbg:tracer(), dbg:p(all, c), dbg:tpl(shop_cart, add, '_').
```

GOOD:
```console
1> recon_trace:calls({shop_cart, add, '_'}, 10).
2> recon_trace:calls({shop_cart, add, fun(_) -> return_trace() end}, {50, 1000}).
3> recon_trace:clear().
```

### DBG-06 Diagnose mailbox growth: find the process, then the cause
- **Rule:** Find the process with `recon:proc_count(message_queue_len, N)`, or check one with `erlang:process_info(Pid, [message_queue_len, current_function, current_stacktrace])`. Do not print `messages` of a large queue. Then decide which cause it is: a message no clause matches (CON-05, OTP-11), a handler that blocks or is slower than the senders (OTP-10), or producers with no back-pressure (OTP-08).
- **Why:** A growing queue is only a symptom. `process_info(Pid, messages)` copies the whole mailbox into your shell, which makes the problem worse. `current_function` and the stack show what the process is busy with.
- **Source:** [Erlang in Anger](https://www.erlang-in-anger.com/) (Planning for Overload)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```console
1> process_info(pid(0, 250, 0), messages).     % prints and copies 2 million messages
```

GOOD:
```console
1> process_info(pid(0, 250, 0), [message_queue_len, current_function, current_stacktrace]).
[{message_queue_len,2104331},
 {current_function,{shop_report,build,2}},
 {current_stacktrace,[{shop_report,build,2,[...]}, ...]}]
```

### DBG-07 Suspect refc binary leaks when memory grows and the heaps are small
- **Rule:** If `erlang:memory(binary)` keeps growing while process heaps stay small, run `recon:bin_leak(N)` once to see which processes freed the most binaries after a garbage collection. It collects every process on the node, so run it off-peak or on a node you can afford to disturb, not in a loop. The usual fix is to copy the small part you keep with `binary:copy/1` (EFF-16) or to make the process collect, hibernate or restart when idle (EFF-17). Do not scatter `garbage_collect/0` calls in the code as a fix.
- **Why:** A binary over 64 bytes is stored off-heap and reference counted. A process that holds a sub-binary, or has not collected since it saw the binary, keeps the whole binary alive. A long-lived process that does little allocation may not collect for a long time.
- **Source:** [Erlang in Anger](https://www.erlang-in-anger.com/) (Memory Leaks)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```console
1> erlang:memory(binary).
9461318656
2> [erlang:garbage_collect(P) || P <- processes()].   % collects everything by hand: hides the symptom, names no culprit
```

GOOD:
```console
1> erlang:memory(binary).
9461318656
2> recon:bin_leak(5).
[{<0.311.0>,-31219,[{current_function,{shop_ws,loop,2}}, ...]}, ...]
%% fix shop_ws: keep binary:copy(Part) instead of a sub-binary of the whole frame
```

### DBG-08 Check scheduler utilisation with `scheduler:utilization/1` and `msacc`
- **Rule:** To see whether the node is CPU bound, run `scheduler:utilization(Seconds)` (OTP 21 and later) for a few seconds under load; `recon:scheduler_usage/1` gives the same per scheduler. Then use `msacc:start(Ms)` followed by `msacc:print()` to see where scheduler time goes (running code, garbage collection, waiting, sleeping). Both are part of `runtime_tools`.
- **Why:** Low utilisation with high latency points to blocking or waiting, not CPU, so tuning the code will not help. High utilisation needs the breakdown to tell code, garbage collection and port or NIF work apart. Pass a number of seconds; do not take two samples back to back by hand, the result is misleading.
- **Source:** [scheduler](https://www.erlang.org/doc/apps/runtime_tools/scheduler.html) (utilization/1)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```console
1> scheduler:utilization(scheduler:sample()).     % legal, but pointless: two samples taken back to back
```

GOOD:
```console
1> scheduler:utilization(5).
[{normal,1,0.93,"93.0%"}, ..., {total,0.88,"88.0%"}, {weighted,0.57,"57.0%"}]
2> msacc:start(5000), msacc:print().
```

### DBG-09 Read supervisor reports to find a restart loop
- **Rule:** For a restart loop, look at the first supervisor and crash reports in the log, not the last. The report shows the supervisor, the context (`start_error` means the child failed in `init`, `child_terminated` means it died while running), the reason and the child spec. When the restart intensity is exceeded the supervisor logs it and exits with `shutdown`, and its own parent decides what happens next (OTP-04). Fix the first failure; do not raise the intensity to hide it.
- **Why:** Once the limit is reached, the repeated reports are consequences of the first. A child that fails in `init/1` restarts at once and fails again, so it hits the limit fast. Since OTP 21, supervisor and crash reports go through the default Logger handler; the SASL application is not needed, but progress reports need the `info` log level.
- **Source:** [SASL: Error Logging](https://www.erlang.org/doc/apps/sasl/error_logging.html) (Supervisor report)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```text
%% in shop_sup:init/1, to stop "too many restarts"
SupFlags = #{strategy => one_for_one, intensity => 1000, period => 1}
```

GOOD:
```text
=SUPERVISOR REPORT====
    supervisor: {local,shop_sup}
    errorContext: start_error
    reason: {badmatch,{error,eaddrinuse}}
    offender: [{name,shop_listener},{mfargs,{shop_listener,start_link,[]}}, ...]
%% the listener fails in init: the port is taken, fix the port or the start order
```

### DBG-10 Never stop a remote node from a remote shell
- **Rule:** Connect with `erl -remsh` from a separate node (`erl -name debug@host -remsh app@host`, cookie from `~/.erlang.cookie`). Leave the session with Ctrl+G and then `q`, which ends your local `erl`, not the remote node. Never type `q().`, `init:stop().`, `halt().` or `erlang:halt()` in it: they run on the remote node and stop it.
- **Why:** In a remote shell every expression you type is evaluated on the remote node, including the ones that stop the VM. Production nodes have been taken down by a habit of typing `q()` to leave. Evaluate only short, bounded expressions there and use the tools of DBG-04 and DBG-05.
- **Source:** [shell](https://www.erlang.org/doc/apps/stdlib/shell.html) (Remote Shell, JCL mode)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```console
$ erl -name debug@app1.example.org -remsh app@app1.example.org
(app@app1.example.org)1> q().      % stops the production node
```

GOOD:
```console
$ erl -name debug@app1.example.org -remsh app@app1.example.org
(app@app1.example.org)1> recon:proc_count(memory, 3).
(app@app1.example.org)2> ^G
User switch command
 --> q                              % ends only the local erl that hosts this shell
```
