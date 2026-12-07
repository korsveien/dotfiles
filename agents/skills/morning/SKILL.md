---
name: morning
description: Start the work day. Summarize new e-mail, get the calendar events for today and update the daily note in Obsidian. Use when the full prompt is a morning greeting such as "start", "god morgen" or "ohayou".
allowed-tools: Bash(agent-browser:*) Bash(lsof:*) Bash(date:*) Read Edit Write
---

# morning

The skill gets the e-mail and the calendar for today from Outlook, and adds the agenda to the daily note. Do not add the tag `#ki`. The notes are personal. Use the skill `outlook` for all reads from Outlook. Its rules apply here also.

## 1. Find the date

```bash
LC_ALL=C date +'%Y-%m-%d %a'
```

The output is the name of the daily note, for example `2026-12-02 Wed`. The daily note is:

```
/Users/peder.korsveien/git/sb1u-personal-notes/Daily/<YYYY-MM-DD ddd>.md
```

## 2. Connect to Outlook

Follow «Connect» in the skill `outlook`. If the user is not logged in, ask the user to log in and stop. Continue when the user says that the login is complete.

## 3. Get the new e-mail

New e-mail is unread e-mail in the inbox. Read both tabs:

1. Open the inbox.
2. Set `window.__outlookOpts={unreadOnly:true,max:80}`.
3. Select `Fokusert` and run `mail-list.js`.
4. Select `Annet` and run `mail-list.js`.
5. Select `Fokusert` again.

Do not open the e-mails. Use the preview in the label.

## 4. Get the calendar

Open the view `day` and run `calendar-events.js`. Sort the events by start time.

## 5. Update the daily note

Read the note first. If it does not exist, make it with the content of `/Users/peder.korsveien/git/sb1u-personal-notes/_maler/Daily.md`.

The user wrote the note. Follow these rules:

- Add new bullets only. Do not change or remove other text.
- Write flat bullets under the headings that are in the note. Do not add headings.
- If a bullet for the same event or task is already in the note, do not add it again.

Under `## Agenda`, add one bullet for each event:

```markdown
- 11:35–12:00 Vis og fortell - BM Distribusjon
- 12:10–13:00 Frontend Tekmøtet, tentativ
```

- Do not add cancelled events.
- Add `, tentativ` after the title if the status is `Tentative`.
- If `Møter/<YYYY-MM-DD> <title>.md` exists in the vault, write `[[<YYYY-MM-DD> <title>]]` in place of the title.

Under `## Oppgaver`, add one task for each e-mail that asks the user to do something. Examples are a direct question, a review request or a deadline. If the note has `## Dagens gjøremål` and no `## Oppgaver`, use `## Dagens gjøremål`.

```markdown
- [ ] Svar Mai om flytting av teammøtet
```

Do not make tasks from newsletters, notifications or e-mail for information only.

## 6. Answer the user

Answer in Norwegian. Keep the answer short:

1. **Dagen:** the events for today, one line each, with the time. Name the cancelled events at the end.
2. **E-post:** the new e-mail in two groups. «Krever handling» first, then «Til orientering». Put notifications and newsletters on one line with the count.
3. **Notatet:** a link to the daily note and the number of bullets that you added.

Write the link to the note as a `file://` link. Encode the space in the file name as `%20`.
