# Contextual search and agent recovery

This report records the implementation and measurements from November 6, 2026, for Lens, Quickshell and `velora-agentd`.

## Implementation

- The first search pass combined names, paths, parent directories and indexed text. A bounded spelling dictionary lived inside the encrypted index. The parser could use `folder` and `config` together while still matching assignment numbers exactly.
- Model-free tests covered `shad nlp hw1`, `velora folder hupr config`, unfamiliar projects, reordered terms, document content, partial matches and competing `hw10` results. A separate local-model test used a Russian query about the first homework assignment to find an English document.
- Explicit paths restricted the search scope. An inferred folder increased a candidate's relevance while keeping other matches eligible. Results exposed spelling corrections and missing terms.
- The local IntentRouter distinguished searches, questions, actions and ambiguous requests. Typing classified the input without starting generation. Enter activated the selected result by its identity even when the list refreshed.
- Submitting from search created a separate chat and saved it before execution. Both interfaces shared history, drafts, transaction status, rollback and approvals.
- Agent protocol version 3 introduced stable identifiers, persistent duplicate detection, status queries and rollback requests. Reopening history did not restore permissions or replay tool calls.
- Each supported change required approval and a prepared journal. Commands ran on an isolated copy with network and desktop IPC disabled. Applying the resulting diff required separate approval. The implementation closed earlier paths through shell commands, Config writes and preset IPC, and protected the executor, its programs and policy files from agent tasks.
- The local executor rolled back a whole task on error, cancellation or crash recovery, preserving conflicting user edits. Settings exposed manual rollback, explicit checkpoint deletion and a default storage budget of 2 GiB.
- New configurations defaulted to local AI. Sending context to a cloud model required permission. Screen locking and policy changes revoked pending approvals.

## Measurements

The release build ran on an **AMD Ryzen AI 9 HX 370 with Radeon 890M**. Timings covered a full search engine call, including scope checks. QML rendering fell outside the timed interval.

| Objects | Warm index p50 | Warm index p95 | First query on a new connection p95 | Cached repeat p95 | Process RSS |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 10,000 | 0.44 ms | 1.03 ms | 1.83 ms | 0.165 ms | 25.7 MiB |
| 100,000 | 0.60 ms | 5.97 ms | 8.41 ms | 0.196 ms | 25.8 MiB |

Warm-index trials cleared the result cache before each measurement. New-connection trials opened the encrypted database with empty application caches and a warm OS cache. The raw JSON reports connection-opening time separately. The trials excluded the first migration of an older index.

All eight synthetic regression queries ranked the expected object first, giving Recall@5 and nDCG@10 of 1.0 on this set. First results were available before model startup. During a one-second idle sample the search process used about 0.01% CPU. The benchmark collected no device power or battery-life measurements.

A separate Node test ran the production IntentRouter on 10,000 queries and measured classification p95 at about 0.005 ms. The keystroke-to-frame latency and the 100 ms visual response target were not measured on hardware.

The recorded outputs include raw lexical timings and both model-based validation sets. [Lexical measurements](../tools/velora-searchd/evaluation/lexical-benchmark.json) · [9 neural scenarios](../tools/velora-searchd/evaluation/neural-validation.json) · [66 functional scenarios](../tools/velora-searchd/evaluation/functional-validation.json)

Run the lexical benchmark from the repository root.

```sh
cargo run --release --locked --offline --manifest-path tools/Cargo.toml \
  -p velora-searchd --example lexical_benchmark -- 10000 100000
```

## Validation at the time of the report

The passing suites included 28 Rust search tests, 12 Rust agent tests, 4 contextual and 5 service-level search tests, 26 isolated agent checks, 15 journal and security checks, 21 QML scenarios, 9 chat storage tests and 3 real-component launch and approval checks. Additional passes covered 9 neural and 66 functional scenarios with installed local models, the IntentRouter, legacy chat, Settings and the sidebar.

The cases covered path substitution, hard links and symbolic links, stale permissions, duplicate delivery, recovery after SIGKILL, conflicts with later user edits, command cancellation, storage limits and an injected ENOSPC during checkpoint preparation. UI tests exercised Enter during result reordering, withdrawal of cloud permission, screen locking and diff display.

The following commands exercise the main suites. The isolated graphical fixtures had private D-Bus instances, processes and network namespaces, with a read-only mount of the working filesystem.

```sh
cargo test --locked --offline --manifest-path tools/Cargo.toml -p velora-agentd -p velora-searchd --lib
python3 -m unittest discover -s tests -p test_agent_transactions.py -v
python3 -m unittest discover -s tests -p test_intent_router.py -v
python3 -m unittest discover -s tests -p test_ai_execution.py -v
python3 -m unittest discover -s tests -p test_agent_qml.py -v
python3 -m unittest discover -s tests -p test_chat_store.py -v
python3 tests/run_isolated.py -m unittest discover -s tests -p test_agent.py -v
python3 tests/run_isolated.py -m unittest discover -s tests -p test_agent_pages.py -v
```

## Recovery limits and deployment

At the time of this implementation, rollback covered supported file operations. Agent-triggered application actions, arbitrary clicks, presets and document opening were disabled pending verified recovery adapters. Users could open a search result directly. The executor rejected unsupported ownership, special files and links. It restored directory contents and permissions, with no guarantee on directory timestamps. A conflicting user edit kept its checkpoint for manual resolution.

Semantic refinement ran asynchronously. Cold model loading and complex queries could take substantially longer than the initial lexical and contextual pass.

On November 6, the release binaries `tools/target/release/velora-agentd` and `tools/target/release/velora-searchd` were installed in `~/.local/bin` on the test machine. The shell loaded the checkout through a symlink. The previous binaries were saved in `cache/runtime-update/20261106-135257`. A startup check with the real state directory confirmed protocol 3 and a mode-0700 journal without starting a model. A shared mode-0755 Velora state directory retained its permissions, and an unsafe parent directory was rejected. All 17 journal checks and 15 installation checks passed.

The installer explicitly built all native packages it installed, independently of Cargo's `default-members`. The shell and executables required a coordinated update because the new shell rejected the old agent protocol. First opening an older index migrated its dictionary transactionally, preserving embeddings and selected sources.

The classic search ListView had followed its selected item during result reordering, scrolling 743 pixels in the regression case. The fix preserved the viewport and expanded results during background refreshes. Enter only activated a visible selection, and arrow-key navigation resumed inside the viewport. All four real QML component checks passed, including a list refresh after scrolling beyond the first 15 rows.
