# Contributing

Rules for adding or changing skills in this repo. The `skills` CLI is unforgiving
about layout and frontmatter: a skill that breaks these rules is dropped from
discovery with no warning, so read this before opening a PR.

## Layout

Every skill lives at `skills/<category>/<name>/SKILL.md`, exactly two directories
deep. The CLI does not look any deeper, so a skill nested at depth three is
invisible to users.

Categories:

- `platform` — reference skills for a Cloudinary capability (uploads,
  transformations, docs lookup)
- `frameworks` — patterns for using Cloudinary in a specific framework or SDK
- `use-cases` — end-to-end recipes that combine several capabilities
- `utilities` — tools that do a job using Cloudinary

Category directories are created with their first skill. Do not add a README or
placeholder to an empty category.

Users install skills by name, not by path, so the category is invisible to them.
Moving a skill between categories does not affect existing installs.

## Frontmatter

```yaml
---
name: cloudinary-example
description: "Reference for <capability>. Use when <trigger phrases>."
license: MIT
metadata:
  author: cloudinary
  version: '1.0.0'
---
```

- `name` must equal the directory name.
- `name` and `description` must both be strings. If either is missing, or the
  frontmatter fails to parse, the skill silently vanishes from discovery.
- A description containing a colon must be quoted. Unquoted, YAML reads the colon
  as a nested key, the description is no longer a string, and the skill vanishes.
- Include `license`, `metadata.author`, and `metadata.version` (semver).
- Set `metadata.internal: true` on a work-in-progress skill that should not appear
  in the default install. Users can reveal it with `INSTALL_INTERNAL_SKILLS=1`.
- Set `metadata.plugin: true` on a skill that should also ship in the
  [Cloudinary plugin](https://github.com/cloudinary-devs/cloudinary-plugin). See
  [Releasing](#releasing).

## Description shapes

Agents see the catalog as a flat list of names and descriptions, so every
description does two jobs. It opens with a clause that self-locates the skill in
that list, then follows with a "Use when..." sentence that carries the trigger
phrases.

| Category | Opening shape |
|---|---|
| Platform | `Reference for <capability>.` |
| Frameworks | `Patterns for using Cloudinary in <framework>.` |
| Use-case | `End-to-end recipe for <outcome>.` |
| Utility | `Tool that <does X> using Cloudinary.` |

Rules:

- The opening clause never contains a colon before its first period unless the
  whole description is quoted.
- Trigger phrases live in the "Use when" sentence, not in the opening clause.

Existing skills predate these shapes and are not yet retrofitted. New skills must
follow them.

## Referencing other skills

Refer to another skill by its name only, for example "use cloudinary-docs for
anything outside this skill's scope". Never reference another skill by file path.
Installed paths differ per agent and per install scope, so a path that works on
your machine will be wrong on someone else's.

## Versioning

Bump `metadata.version` on any content change to a skill, including its
references and assets. Moving or renaming files with identical content does not
bump the version; the lock-file hash is unchanged and `skills update` correctly
reports nothing to do. CI enforces this on every PR: a skill with changed
content and an unchanged version fails the `versions` job.

## Documentation links

Every link to a Cloudinary docs `.md` page or `llms.txt` must carry
`?install_source=skillspack&referrer=<skill>-skill` so traffic from skills is
attributable. Use the same `referrer` value throughout a skill, for example
`trans-skill` or `react-skill`. CI fails the `links` job on any link missing
either param.

## Version check block

Every `SKILL.md` carries a "Before you start: check this skill is current"
section directly under its H1, between `version-check:start` and
`version-check:end` comments. It is generated from
`templates/version-check.md`, so never edit it in a skill. Edit the template,
then run `scripts/check-version-block.sh --fix` to rewrite every skill, and bump
the version of any skill that isn't already ahead of `main` on your branch
(one bump per branch, see Versioning). The block includes the skill's version, so also run
`--fix` after every version bump. A new skill gets the block the same way. CI fails the
`version-check-block` job on a missing, edited, or misplaced block.

## Releasing

Merging to `main` publishes the change straight away to anyone who installs the
skills from this repository. Two other places pick it up a little later, usually
within a working day:

- The [Cloudinary plugin](https://github.com/cloudinary-devs/cloudinary-plugin),
  which carries a copy of every skill that sets `metadata.plugin: true` in its
  frontmatter. Set the flag in this repository to add a skill to the plugin.
  Removing the flag doesn't remove the skill: that takes a change in the plugin
  repository.
- The skills index on cloudinary.com, which the version check in each skill
  compares against, and which `npx skills add https://cloudinary.com/documentation`
  installs from.

Cloudinary maintainers release those two together, so the index never shows a
version that plugin users can't get yet.

One change in this repository needs a matching change in the plugin repository.
The plugin builds its own version-check block from `templates/version-check.md`
in this repository. If you reword the "Newer:" line or the `install_source`
parameter in that template, open a PR in the plugin repository that updates its
`scripts/sync-skills.mjs` to match. Until that PR merges, the plugin can't sync
new skill versions.

## Tests

A skill's tests, if it has any, live in `tests/<skill-name>/` at the repo root,
not inside the skill directory, so they don't ship to users who install the
skill.

## Local check

Before opening a PR, run the same checks CI runs:

```bash
scripts/check-discovery.sh
scripts/check-links.sh
scripts/check-version-block.sh
scripts/check-versions.sh origin/main HEAD
```

The discovery script compares the `name` in every `SKILL.md` under `skills/`
against the names the skills CLI actually lists, and names any skill that is
missing. A missing skill means it is being dropped: check for bad frontmatter,
an unquoted colon in the description, a missing `name` or `description`, or a
directory nested at the wrong depth. The other three scripts report any untracked
doc link (and fail if they find no links at all), any missing or edited
version-check block, and any changed skill whose version was not bumped. CI (`.github/workflows/skills-discovery.yml`) runs all
four and fails the PR on the same conditions.
