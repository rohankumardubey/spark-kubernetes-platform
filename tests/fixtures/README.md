# Test fixtures

Streaming event fixtures are materialized by `scripts/produce_events.py` from
stable IDs and relative UTC offsets. This keeps expected outcomes repeatable
without letting fixed historical timestamps become late as the repository
ages.
