---
name: linking-rules
description: Use for anything to do with the rules in docs/behaviour - writing one or changing its words, changing behaviour that a rule describes, linking rules to code and tests with tracey (r[impl ...], r[verify ...]), or when the rules check or CI fails on a stale or unknown link, or on a rule that changed without a new version. Says how to break a rule safely to see whether its test notices, and what tracey misses.
---

# Rules and their links

A rule says one thing that a test can check, without reasons. Its ID stays when its words change. An area is linked if its file is in tracey's configuration. There, follow "Change a linked rule", also for a rule that has no link yet, and link a new rule right away. In any other area a rule has no version and no links, and tracey says nothing about it: `uncovered` finds 0.

tracey only says whether a link is there. Whether the code does what the rule says, and whether the test would notice if it didn't, is found out here, by you. That is what the work is for: among the first 25 rules that were linked, five had a weak test or none, and a green check showed none of them.

Commands and files of this repository are at the end, under "In Celadon".

## Link an area

Configure the area first, so that tracey lists what it lacks. That takes in the whole file, also if you link only some of its rules. Then, for each rule:

1. **Find the code that makes it true.** `r[impl <rule>]` goes in a comment there: one place, or the few that only do it together. Not at what merely takes part, such as a caller or a handler that passes it on.
2. **Compare the two.** If the code breaks the rule, also only in a rare case, ask the user which one is right. Change neither on your own.
3. **Break the rule and run its test**, as below.
4. **Link the test only once you saw it fail for that.** `r[verify <rule>]` goes above the test. If the test still passed, it is too weak, however well its name fits: fix it or write one, and break the rule again.

A rule that can't be tested stays without a `verify` link. Tell the user which and why. Report also which tests you had to fix or write, and how you broke each rule.

## Break a rule safely

Commit what you have first. Then nothing is lost when you restore, and the broken code is all that `git diff` shows:

```bash
git status --short   # has to be empty, as the restore throws away everything that isn't committed
# Break the rule, look at `git diff`, and run the test.
git restore --staged --worktree :/ && git status --short   # right after the test. Has to be empty again
```

- Amend your own commit until the work is done, never one that was there before. On the way it may have stale links.
- Break a rule once for each thing it claims: "takes no pack, no ticket and no coins" is three.
- Break it at the code with the `impl` link. If something else still upholds the rule, such as a constraint in the database, break that too for the test, and consider whether it needs a link.
- If the test passes, look at its fixture, which may do by itself what the code should.
- See in the diff that the break is there before you believe a test that passes, and in the output that the test ran. An edit by script that matched nothing looks the same as a weak test.
- Break what the rule says, with the smallest change that still compiles. A build that fails proves nothing, and neither does a test that fails for another reason: read its message.
- A test that depends on timing has to fail nearly every time. Run it some 20 times, and not from a cache.

## Change a linked rule

1. Change its words, `git add` the file and run `tracey bump`, which raises the version, as in `r[store.lanes+2]`. Any change to the words needs it, also a typo, because CI compares the text. `tracey bump` sees only what is staged, so raise the version by hand if the words are committed already. If you change the words again, check every link again. Before a commit nothing reminds you: `tracey bump` says that no new version is needed, and links you raised stay green. After a commit, bump again.
2. `tracey kill; tracey query rule <rule>` lists its links, a test's twice. Go to each, and change the code and the test until they do what the new words say. Break the rule as above, to see the test fail for each new claim. If it isn't clear what the code should do in some case, ask the user.
3. Only then raise the links, each after you checked that place. Raising says "I looked here", so never do it with a search and replace to get the check green.

## Check

```bash
tracey kill   # after every edit, before you ask anything: its daemon may answer for the files as they were
tracey query validate --spec-impl <spec>/<impl> --deny warnings   # the check, in a second
tracey query uncovered --prefix <area>   # rules without an impl link
tracey query untested --prefix <area>    # rules with an impl link and no verify link
tracey query stale                       # links to an older version, which the two above count as links
tracey pre-commit                        # staged rules that changed without a new version. It passes if nothing is staged
```

CI does the last one for the whole branch, against its base.

The check passes in spite of:

- **Code that changes while its rule stays.** Only the test notices, which is why it has to be a good one.
- **Links that it doesn't see**: written wrong, as in `r[implements ...]`, in SQL, in a file where it finds no code (https://github.com/bearcove/tracey/issues/218), or in a folder that the configuration or the check leaves out. `scripts/unseen-links.sh`, in this skill's folder, lists most of them. Commit and run it before you start and when an area is done: the links it sees should rise by those you wrote. Link a rule that depends on SQL where the code uses the result.

## In Celadon

- **The check** as CI runs it: `nix build .#rules-check --no-link -L`. So for the links that it doesn't see: `.claude/skills/linking-rules/scripts/unseen-links.sh nix build .#rules-check --no-link -L`. For `validate`, take the name from `--spec-impl` in `nix/default.nix`.
- **A new area** goes into `include` of the one spec in `.config/tracey/config.styx`, as `docs/behaviour/<area>.md`. Don't add a spec per area: each would report the faults of all. If the spec is still called `store`, rename it to `behaviour`, in `nix/default.nix` too. Correct the comments in both files that say only the store is linked.
- **A new folder of code** goes into `include` or `test_include` there, and into `rules-check` in `nix/default.nix`.
- **Tests**: `nix develop -c go test ./internal/game -count=1 -run <test>`, with `-count=20` for timing, and `nix develop .#ios -c swift test --package-path ios/Kit --filter <test>`, which takes about two minutes the first time. tracey is in `nix develop` as well.
