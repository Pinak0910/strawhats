# Contributing

- **Your own version:** fork the repo and change the fork however you like (MIT, see [LICENSE](LICENSE)).
- **Changes here:** only by a pull request from your fork. Nothing lands until the owner approves it.
- **Tests:** run `bash tests/cli.sh && bash tests/docs.sh && bash tests/map.sh` and include the result in the pull request.
- **Module map:** a new file needs a row in [`strawhats.modules`](strawhats.modules); keep each `uses` true. `tests/docs.sh` fails on a file in no module.
- **Privacy:** keep private lessons out of pull requests. Don't paste anything from your local lessons folder (`strawhats lessons` prints its path), or names of private projects, into code, docs, commit messages or PR text.
