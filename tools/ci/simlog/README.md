# The simulator's log of a UI test run, read on Linux

`ui-results-N` (an artifact of ui-check) holds `pad.xcresult` and `phone.xcresult`. Inside are the app's prints and everything the
simulator logged, minute by minute: whether a touch arrived, whether a drag began, who took it.

    pip install zstandard
    python3 -I tools/ci/simlog/tree.py pad.xcresult /tmp/tree
    find /tmp/tree -name '*StandardOutputAndStandardError-app*'      # the app's prints (TestTrace: TABDRAG … for a dragged tab, UNDO …, STRETCH read …)
    cargo run --release --manifest-path tools/ci/simlog/Cargo.toml -- "$(find /tmp/tree -name system.logarchive)" > /tmp/log.txt
    grep druid /tmp/log.txt                                          # a drag's life; "Synthesizing event" is what the test did, and when

The log is hundreds of MB: always grep it. The times are UTC.
