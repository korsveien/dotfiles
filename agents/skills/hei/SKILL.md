---
name: hei
description: Start the work day. Record the Claude Code usage for the previous workday in the daily note for that day, and make the daily note for today in Obsidian.
disable-model-invocation: true
allowed-tools: Bash(date:*) Bash(/Users/peder.korsveien/.claude/skills/hei/scripts/claude-usage.py:*) Read Edit Write
---

# hei

The skill records the Claude Code usage for the previous workday in the daily note for that day. Then it makes the daily note for today if it does not exist. Do not add the tag `#ki`. The notes are personal.

The daily notes are in `/Users/peder.korsveien/git/sb1u-personal-notes/Daily/`. The template is `/Users/peder.korsveien/git/sb1u-personal-notes/_maler/Daily.md`.

The user wrote the notes. Follow these rules:

- Add new bullets only. Do not change or remove other text.
- Write flat bullets under the headings that are in the note. Do not add headings.
- If a bullet for the same thing is already in the note, do not add it again.

## 1. Record the Claude Code usage for the previous workday

1. Get the usage:

   ```bash
   /Users/peder.korsveien/.claude/skills/hei/scripts/claude-usage.py --json
   ```

   The script uses the previous workday. On a Monday, it is the Friday before. Usage on Saturday and Sunday is not recorded. The field `note` is the name of the daily note for that day, for example `2026-12-04 Fri`.

   The script reads the logs in `~/.claude/projects/` and counts each API response one time. It calculates `usd` with the list prices of Anthropic. The bill from Amazon Bedrock can be different. It gets the USD/NOK rate from Norges Bank. If Norges Bank does not answer, `nok` is `null`.

2. If `tokens` is 0, go to step 2.
3. Read `Daily/<note>.md`. If it does not exist, make it with the content of the template.
4. If a bullet that starts with `- Claude Code:` is in the note, do not add a new one.
5. Add one bullet at the end of the section `## Oppsummering`:

   ```markdown
   - Claude Code: 62,5 millioner tokens, 33,02 USD, 325 NOK
   ```

   Write the tokens in millions with one decimal, the USD with two decimals and the NOK with no decimals. Use a decimal comma. If `nok` is `null`, leave out the NOK. If `unpriced_models` is not empty, add `, uten pris for <model>`.

## 2. Make the daily note for today

```bash
LC_ALL=C date +'%Y-%m-%d %a'
```

The output is the name of the daily note, for example `2026-12-02 Wed`. If `Daily/<YYYY-MM-DD ddd>.md` does not exist, make it with the content of the template.

## 3. Answer the user

Answer in Norwegian. Keep the answer short:

1. **Claude <weekday>:** the tokens, the USD and the NOK, and a link to the note for that day. Write the weekday in Norwegian, for example «Claude fredag». If `tokens` is 0, say that there was no usage.
2. **Notatet:** a link to the daily note for today. Say if you made it.

Write the links to the notes as `file://` links. Encode the space in the file name as `%20`.
