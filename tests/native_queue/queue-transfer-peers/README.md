# Concurrent native queue transfers

A fresh menu Host with two real clients (EN/RU), the full selected pack, original
native book producers and ordinary action durations. Compatible cases share one
world and game lifecycle. Select any nonempty ordered subset:

- `disjoint-returns`: distinct earned books return independently.
- `shared-capacity`: two books compete for one native unit of destination space;
  verify the original reservation/rejection and exact carried-item retention.
- `contested-pickup`: two clients request one physical book. Verify one owner,
  one rejected pickup and no invented earned return. The queue-enabled loser
  must retain its independent root-book tail using a fresh exact singleton
  refusal; the queue-disabled control keeps the native tail-loss behavior.
  Unknown, batch, prior-effect and unreviewed dependency shapes stay unsupported.
- `partial-accepted`: one real adjacent walking step lets the native bulk-grab
  producer group two light items. The reviewed CleanUI menu replacement remains
  active and uses the original native transfer constructors/grouping. The producer
  runs through `Operations.run`, the same shared command boundary as the real
  context-menu click. Pending actions must share that owner and remain natively
  mergeable; no queue entries or merge permissions are fabricated. After the
  real server accepts that exact two-entry request, a disposable source-gated probe moves only its second item
  to another fixture shelf through native container operations and replication.
  The original update then applies its first entry and returns false. Verify
  the server's silent Reject/removal, both clients' actual replicas and the
  requesting client's natural expiry. Preserve the paid prefix and untouched
  second item; a Lua finish or absent-byte Done query grants no singleton
  cleanup, Keep or replay authority.
- `lost-done`: last when selected. A disposable, native-source-gated probe drops
  only one exact fresh transaction's Done. Accept, Reject, native work and
  container replication remain unchanged. The server must confirm the physical
  effect before ordinary client cancellation; unknown cannot acquire Keep,
  completed-return pairing or automatic replay.

```sh
python3 tools/check_action_queue.py run "$OUT" \
  --suite queue-transfer-peers --kind mp --mode toolkit --mods selected \
  --cases disjoint-returns,shared-capacity,contested-pickup,partial-accepted,lost-done \
  --config "$CONFIG" --game "$PZ_GAME" --jdk "$PZ_JDK" --workshop "$PZ_WORKSHOP"
```

The JSON configuration requires `mp_host: true`; use a current full pack lock
and explicit candidate sources as described in the common runner guide. A
matching `--mode native` run is the queue-disabled control. Both profiles use
silent settings and disabled VOIP; common FIFO/resource/desktop ownership applies.

Before launching the partial case, staging runs the probe's headless source,
real wrapper-factory, Lua/Java argument and client/server epoch checks against
the effective staged mod layers. Unsupported CleanUI producers or entry bindings
fail preparation before a game window is created. Client readiness uses the
native client connection state; the server retains its own fully-connected flag.
Probe rejection reasons are scalar diagnostics and fail the phase promptly.

Authority snapshots count every owned ID across both player inventories and the
fixture shelves and preserve original actor items. Stop observations precede
native transaction removal. Neither advisory receipts nor the vacuous terminal
queries for an absent byte substitute for physical outcomes. Cleanup requires
both peers to drain and acknowledge phase removal. Unsafe/unknown state is not
rolled back into a fabricated successful phase.

This bank does not qualify WAN behavior, late replies after byte reuse, arbitrary
batch recovery or every queue action family. The controlled partial case qualifies
conservation and protected failure handling, not automatic batch recovery.
The signed/zero/reused-byte allocator regressions live in `NativeTransferRequestsChecks`.

## Independent Grab after a contested pickup

Use `{"mp_host": true, "peer_independent_grab": true}` as suite options for
`--cases contested-pickup` in both modes. Keep the same selected pack,
candidate sources and other runner options. Use fresh output directories.

```sh
python3 tools/check_action_queue.py run "$NATIVE" \
  --suite queue-transfer-peers --kind mp --mode native --mods selected \
  --cases contested-pickup --pack-lock "$PACK_LOCK" --config "$CONFIG" \
  --game "$PZ_GAME" --jdk "$PZ_JDK" --workshop "$PZ_WORKSHOP"
python3 tools/check_action_queue.py run "$TOOLKIT" \
  --suite queue-transfer-peers --kind mp --mode toolkit --mods selected --control "$NATIVE" \
  --cases contested-pickup --pack-lock "$PACK_LOCK" --config "$CONFIG" \
  --game "$PZ_GAME" --jdk "$PZ_JDK" --workshop "$PZ_WORKSHOP"
```

Both actors request the same front book from the first shelf. Each follows
with the reviewed CleanUI Grab of its own book on the second shelf. The
winner completes the original borrowed-book chain and the independent Grab in
both runs. With Toolkit enabled, the loser preserves the independent Grab
after the exact singleton rejection. The native control clears the loser's
tail and leaves that actor's second book on its original shelf. The server
checks exact ownership, untouched original inventory, unchanged tail book
pages and the absence of spurious returns.

The permission covers the reviewed adjacent storage helper's no-route branch
and a single transfer with its own operation token. The transfer still uses
ordinary native capacity and transaction checks. The cost profile requires a
separate run.

## Exclusive Host contention measurement

Add `"peer_contention_cost": true` next to `"mp_host": true` in the same full-pack
configuration used for both runs. Use fresh output directories and the same
locked candidate sources and runner options.

```sh
python3 tools/check_action_queue.py run "$NATIVE" \
  --suite queue-transfer-peers --kind mp --mode native --mods selected --exclusive \
  --cases disjoint-returns,shared-capacity,contested-pickup \
  --pack-lock "$PACK_LOCK" --config "$CONFIG" --game "$PZ_GAME" --jdk "$PZ_JDK" --workshop "$PZ_WORKSHOP"
python3 tools/check_action_queue.py run "$TOOLKIT" \
  --suite queue-transfer-peers --kind mp --mode toolkit --mods selected --exclusive --control "$NATIVE" \
  --cases disjoint-returns,shared-capacity,contested-pickup \
  --pack-lock "$PACK_LOCK" --config "$CONFIG" --game "$PZ_GAME" --jdk "$PZ_JDK" --workshop "$PZ_WORKSHOP"
python3 -m tools.queue_checks.adapters.queue_peers_costs "$TOOLKIT/report.json" "$NATIVE/report.json"
```

The cost profile uses ordinary singleton requests and rejects combinations with
the two fault cases. It requires the second contested request to reach the Host
while the first accepted request is outstanding. The disjoint case acts as a
control and still records arrival separation. The paired output requires
matching native transfer work and terminal outcomes. Each run also checks its
own reader-tail outcome, which differs by mode after a rejected pickup.

The probe reports elapsed nanoseconds inside the client native transaction
constructor and the Host Request handler, plus the count and payload bytes the
native transfer serializer wrote by Request/Accept/Done/Reject. The Host overlap
window ends at the earlier request's terminal encoding. Measurements use
monotonic clocks local to each process and include the attached probe's overhead.
Payload counts cover the measured transfer messages. Packet framing, inventory
replication, retransmission, aggregate transport load, WAN delay and frame cost
are outside this sample.
