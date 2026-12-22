# Ideas for Retyper, 22 December 2026

Two parts: what people complain of and ask for in wrong-layout fixers, then every candidate for Retyper, best first.

## 1. What people say

**What the counts rest on.** 303 posts by users from 22 December 2025 to 22 December 2026: 162 issues on GitHub, 33 comments on
Habr, 33 on Hacker News, 24 on opennet.ru, 23 on dou.ua, 18 on linux.org.ru, 10 elsewhere. One post can count in several groups.

Read with care: most GitHub issues are about small new tools, many of them on Linux (RuSwitcher 41, WaySwitch 28, KeySwitch 12);
Punto and Caramba have no public tracker and appear only through others. About 30 posts are about macOS's or Windows' own
layout switching. Quotes outside GitHub came through a reading tool. Reddit and Apple's forum could not be read. Nobody here
wrote about Retyper itself.

| Group | Posts | What goes wrong or is asked |
|---|---|---|
| Keys | 55 | Double Shift, Caps Lock or a modifier does not work, fires by accident, or cannot be set. |
| Layout state | 53 | The system switches late, twice or not at all; no layout per window as on Windows. |
| Certain apps | 44 | Spotlight, browsers' page fields, terminals, IDEs, games. |
| Not fixed | 33 | Short words, words with ж, х, ю, б at the end, words before a comma. |
| Other languages | 27 | Hebrew, Greek, Spanish, own layouts, three at once. |
| Another system | 23 | A Mac, Windows or Linux version. |
| Privacy | 23 | "A keylogger"; who made it and where the keys go. |
| Garbled text | 21 | The first letter stays, the word is erased and nothing comes. |
| A sign | 19 | A flag, a colour or a sound for the layout; or fewer of them. |
| Selection | 19 | A sentence or several words cannot be converted, or one word of them stays. |
| Updates | 17 | A release or a new system breaks it. |
| Other programs | 15 | Dictation apps, completion, a second switcher. |
| Exceptions | 14 | Per word, per app, for brands and slang. |
| Permissions | 12 | Lost, asked again, refused. |
| Fixed wrongly | 12 | Abbreviations, laughter, code. |
| Passwords | 9 | Secure fields, the login screen. |
| Typing slips | 8 | Accidental Caps Lock, two capitals. |
| Ukrainian | 7 | Missing, or mixed up with Russian. |

**The same words by hand, again and again**
- "111 автопереключений и 165 ручных конвертаций": by its own count a user corrects by hand more than the app does. [Punto Native #11](https://github.com/rshagiev/punto-switcher/issues/11)
- "если слово из 2 букв, то переключение не срабатывает" [WaySwitch #95](https://github.com/Wetoshkin/WaySwitch/issues/95)
- "мне проще будет вручную вернуть исходную раскладку, чем постоянно исправлять такие слова самостоятельно" [RuSwitcher #64](https://github.com/rashn/RuSwitcher/issues/64)

**Whole sentences**
- "Sometimes I only notice the wrong layout after typing a whole sentence." [Layoutless #2](https://github.com/kladaFOX/layoutless/issues/2)
- "Несколько выделенных слов у вас тоже нельзя конвертировать, а бывает очень нужно" [RuSwitcher #38](https://github.com/rashn/RuSwitcher/issues/38)
- "Рандомное слово может не сконвертироваться." [RuSwitcher #51](https://github.com/rashn/RuSwitcher/issues/51)
- "мне не хватает возможности переключить выделенное предложение." [Habr](https://habr.com/ru/articles/1097500/comments/)

**Caps Lock and capitals**
- "не срабатывает автоматическое исправление случайного Caps Lock" [WaySwitch #155](https://github.com/Wetoshkin/WaySwitch/issues/155)
- "если в другой раскладке две заглавные, то автоконвертация не срабатывает" [RuSwitcher #49](https://github.com/rashn/RuSwitcher/issues/49)

**In the way**
- "стирается, а исправленное не появляется" (a chat in a browser) [RuSwitcher #47](https://github.com/rashn/RuSwitcher/issues/47)
- "`gпривет` — первая буква остаётся" (Spotlight) [Punto Native #4](https://github.com/rshagiev/punto-switcher/issues/4)
- "Исключения не спасают: смех каждый раз набирается по-разному." [RuSwitcher #54](https://github.com/rashn/RuSwitcher/issues/54)
- "In Figma, frames start appearing on the canvas by themselves" (a tap of Option as the key) [reLayout #1](https://github.com/vladforfutdinov/reLayout/issues/1)

**The system itself**
- "half of the time layout switch somehow does not do anything on the first press." [HN](https://news.ycombinator.com/item?id=48578647)
- "Я поки не знайшов з нормальною підтримкою української мови, нажаль" [dou.ua](https://dou.ua/forums/topic/50089/#3051471)

**Where Retyper already stands well:** Ukrainian as a full language, nothing sent, open code, free, no flags or sounds, terminals and
code left alone, Spotlight. What is left of the complaints for Retyper: short words, whole sentences, slips of Caps Lock.

## 2. Candidates, best first

Cost is counted in lines of code outside tests. How often a person meets a thing is my judgement, not a count.

### Drafted

1. **The Retype key takes several lines in every app** (`draft/many-lines`): where a selection could only be typed over, lines are
   now pasted, and the clipboard comes back.
   *Whom:* everyone who writes in Claude, Slack, VS Code or a browser and notices too late; weekly. *Cost:* about 95 lines, nothing on
   screen. *Risk:* an app that does not select the text again after Undo ends the cycle there. Never in a terminal.
2. **A word retyped by hand twice is learned** (`draft/learned-words`): «jr → ок» is from then on fixed at its Space; ⌘Z unlearns it.
   *Whom:* everyone, for the short words the detector leaves alone; daily. *Cost:* about 95 lines; lines of a second kind in the
   Exceptions window. *Risk:* a wrong lesson, taken back with one ⌘Z; never right after a word of the script it was typed in.
3. **Caps Lock left on by accident** (`draft/caps-lock`): «пРИВЕТ» becomes «Привет» and Caps Lock goes off.
   *Whom:* everyone who hits Caps Lock beside A; weekly for some, never for who switches languages with it. *Cost:* about 80 lines, no
   setting. *Risk:* small: 9000 common words tested, none came out as another. Correcting typing errors was turned down; here
   the keys were right and the keyboard was in the wrong state, which is what Retyper is for.

### The next five

4. **Only what reads wrong in a selection:** in «hello ghbdtn, rfr ltkf» the first press changes the wrong words and leaves «hello»; the
   next press changes all, as now. *Whom:* who selects a whole mixed line. *Cost:* about 60 lines on the present detector. *Risk:* the
   first press does less than today, so it must be tried by hand first.
5. **The Retype key takes the whole wrong stretch:** if the words before the last one were typed in the same layout and read wrong too,
   they go with it. *Whom:* who looks up after a sentence. *Cost:* about 50 lines; the automatic fix already does this for three words.
   *Risk:* more Backspaces at once; only within the line and only since the last click.
6. **It says why it is silent:** one line in the window, only when something is wrong: «Keyboard input is protected by 1Password» or
   «Accessibility is off». *Whom:* everyone, a few times a year, when it seems broken. *Cost:* about 50 lines. *Risk:* the name of the app
   that holds Secure Input comes from an undocumented system value.
7. **In the Services menu:** «Retype» on the right click over any selected text, macOS's own place for it, with a shortcut of its own in
   System Settings. *Whom:* who does not remember the key. *Cost:* about 50 lines and an Info.plist entry; one more line in a system
   menu that can be switched off there. *Risk:* apps without Services do not show it.
8. **Laughter is left alone:** «аххахах», «хехе», «lol» in any spelling are never changed. *Whom:* chatters. *Cost:* 15 lines and a test.
   *Risk:* none found; the detector should first be measured on a list of them.

### Further down

9. **Belarusian, Bulgarian, Greek, Hebrew:** each needs a word list and a test set of its own; when someone asks.
10. **Two capitals at the start** («ПРивет»): a typing error, not a wrong layout.
11. **Change of case and transliteration of a selection:** asked for by Punto's users; another job than the layout.

### Asked for by others, not brought back

A flag, sound or sign at the cursor, exclusion of apps, a layout per app, text replacements, correction of typing errors. Each was
decided against, and nothing read here answers the reasons.
