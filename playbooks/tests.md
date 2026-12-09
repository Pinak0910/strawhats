# Playbook: tests

Adding or improving test coverage. The product code should not change, except for test seams agreed in DISCUSSION.md.

- **Nami:** list the untested behaviours worth testing, ranked by risk. Slices are split by module. ACs name the behaviours covered, not coverage percentages.
- **Chopper (diagnose):** map the current coverage. Run the coverage tool if the project has one, and list the gaps.
- **Developers:** test behaviour through public interfaces. No sleeps or real network in unit tests. Tests must be deterministic. Franky covers happy paths; Usopp covers edge and error cases.
- **Chopper (checkup):** run the new tests 3 times to catch flakiness.
- **Robin:** would these tests catch a real regression? Remove assertion-free or tautological tests.
- **Zoro (final):** what is the riskiest behaviour still untested?
- **Brook:** document how to run the tests if it isn't already documented.
