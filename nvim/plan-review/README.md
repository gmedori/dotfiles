# plan-review

A Neovim plugin for reviewing a Markdown plan that a coding agent wrote, the way a pull request is reviewed. The reviewer comments on the plan, and one key sends the review to the agent, which revises the plan in place. Neovim reloads the file as it changes on disk.

## Reviewing

`:PlanReview` turns on review mode for the current buffer. The plan then changes only through comments, and every change is saved to disk right away. Long lines wrap at word boundaries, since plans are prose.

| Key | Action |
| --- | --- |
| `c` | Comment on the line, or in visual mode on the selection |
| `<CR>` | Edit the comment under the cursor |
| `dd` | Delete the comment under the cursor |
| `]r`, `[r` | Jump to the next or previous comment |
| `<C-s>` | Send the review to the agent |

A comment is written in a floating window. `:w` or `:wq` saves it, and `:q!` discards it. After a send, new comments are blocked until the agent finishes.

## The comment format

Comments are HTML comments in the plan itself, so the agent reads each one next to the text it's about. A comment starts with a line holding only `<!-- review` and ends at the next line holding `-->`.

```markdown
1. Create `hello.sh` that prints a greeting.
2. Make it executable.
   <!-- review
   > 1. Create `hello.sh` that prints a greeting.
   Name it greet.sh, and have both steps say so.
   -->
3. Run it once to check the output.
```

- A comment goes right after the Markdown block it's about, whether that's a paragraph, a heading, a list item, a code block, a table, or a block quote. It never goes inside a code block, a table, or a quote.
- In a list item, the comment is indented to the item's content, so it stays part of the item.
- A comment on a selection goes after the block holding the selection's last line. Its first line is `> ` and a quote of the selection's first nonblank line, cut to 80 characters. The selection runs from the quoted line through the block above the comment, so the example covers steps 1 and 2.
- A comment without a quote is about the block just above it.
- When several comments follow one block, they appear in the order they were written.
- A comment never contains `-->`, since that would end it early.

## What the agent does with a review

The message the agent receives names the plan's path and tells it to use the plan-review skill, in the gooseOS vault at `Skills/plan-review/SKILL.md`. The agent revises the plan to address each comment and deletes the comment's lines. It answers questions, and explains any disagreement, in its reply, and deletes those comments too. Every comment left in the file is then new. It changes only what the comments call for, and edits the file only after a review or when asked.

The skill also covers how Pi writes a plan and opens it for review.

## Sending

The review goes to Pi through `message-socket.ts`, a Pi extension in the gooseOS vault's `Pi Extensions/` folder. Each interactive Pi session listens on `$TMPDIR/pi-messages/<session ID>.sock`, and its header comment documents the protocol. The plugin sends to the session named by `PI_SESSION_ID`, which Pi sets for the `nvim` it starts with `rex split --env PI_SESSION_ID`. Without it, the plugin lists the listening sessions and asks which one to use.

## Tests

From the dotfiles repo:

```sh
nvim --headless --clean -l nvim/plan-review/tests/run.lua
```
