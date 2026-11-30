# Cardarang: Product

What Cardarang should be and why. This file is about the *experience*; why the code is
built the way it is lives in [docs/adr/](docs/adr/README.md). When a design question comes
up, the answer should be findable here, or the question goes under "Open questions".

> Entries marked _(from chat)_ were collected from conversations with Claude. Priorities on
> the use cases you wrote yourself are Claude's proposal. Keep, change or delete anything;
> this is your document.

---

## 1. Vision

<!-- One paragraph. Template (Geoffrey Moore): For <who> who <need>, Cardarang is
     a <category> that <key benefit>. Unlike <alternative>, it <main difference>. -->

For people who want to remember things without fighting their tool, Cardarang is a
flashcard app that makes studying as quick as swiping. Unlike Anki, it is beautiful,
simple and free on every platform. _(from chat)_

## 2. Who it's for

<!-- Describe the real person using it, starting with yourself: when, where, on
     which device, for how long, and what they are learning. -->

- **Me:** programmer and game developer; uses Linux, macOS, iPhone and the web.
  - **Studies:** German, English, phrases, quotes, jokes, facts; subjects like physics or
    embedded systems.
  - **Sessions:** 5 minutes on the phone on the train, 10 minutes on the phone in a break at
    work, 20 minutes at the desk at home on the MacBook.
  - **Creates cards:**
    - **Capture:** while watching a movie or reading a book, I enter only the new word or
      phrase on the phone (e.g. an iOS quick action on the lock screen), without an
      explanation yet.
    - **Explain:** later on the PC or MacBook, because typing is easier there.
    - **Bulk:** with AI on the PC or MacBook.

## 3. Design principles

<!-- 3 to 7 rules for deciding trade-offs. A good principle rules something out. -->

1. **The main action comes first.** The first thing you see is the button that starts studying. _(from chat)_
2. **Nothing moves.** Controls never jump around between states. _(from chat)_
3. **When in doubt, leave it out.** No feature exists just because other apps have it. _(from chat)_
4. **Studying is binary.** Knew it or not; swipe right or left. FSRS works as well with two
   grades as with four ([ADR 0004](docs/adr/0004-binary-grading.md)). _(from chat)_
5. **Offline first.** Every device works without a connection; sync is invisible. _(from chat)_
6. **Edit in place.** A deck is one long page of whole cards that you read and edit right
   there. No list of titles that opens a pop-up or a detail view of one card.
7. **Uncover, don't flip.** A card shows the front on top and the back below; while studying
   the back is covered until you tap. The card looks the same in a deck and in a session.

## 4. Use cases

<!-- Format: "As <who>, I want <what>, so that <why>."
     Priority (MoSCoW): MUST (no release without it), SHOULD (important, not vital),
     COULD (nice to have), WON'T (decided against, see section 6).
     Add "Done when:" lines for anything that needs a precise definition. -->

### 4.1 Studying

- **MUST**: As a learner, I want to start today's session with one tap, so that studying takes no decisions. _(from chat)_
- **MUST**: As a learner, I want to uncover the answer by tapping the card or pressing Space, and cover it again, so that I can check the question again. _(from chat)_
- **MUST**: As a learner, I want to swipe right when I knew it and left when I didn't, so that grading is instant. _(from chat)_
  - Done when: the card can be dragged before and after revealing it.
- **MUST**: As a learner, I want to go back to the previous card, so that I can look at it again without changing its grade, or change its grade if I graded it wrong.
  - Done when: going back shows the previous card with the grade I gave it; leaving it
    untouched keeps that grade; swiping it the other way replaces the grade; I can step back
    more than one card in a session; this works even if a sync happened in between.
- **MUST**: As a learner on the train, I want to stop a session at any moment, so that a 5-minute ride is enough. _(from chat)_
  - Done when: closing the app mid-session loses no answer, and opening it again continues
    where I stopped.
- **MUST**: As a learner, I want every session to end, so that forgetting a card never traps me in a loop. _(from chat)_
  - Done when: a forgotten card comes back once in the session, and after that waits at least
    ten minutes ([ADR 0011](docs/adr/0011-a-session-ends.md)).
- **MUST**: As a learner, I want the study button to offer only what I can study now, so that it never leads to an empty session. _(from chat)_
  - Done when: a small button in the navigation bar of home and of every deck page shows the
    number of cards ready now; with none ready there is no button.

### 4.2 Creating and editing cards

- **MUST**: As a learner, I want to add a card from anywhere in a few keystrokes, so that writing cards never interrupts me. _(from chat)_
- **MUST**: As a reader or viewer, I want to capture just a word or phrase on my phone in seconds, so that I don't lose it and can explain it later. _(from chat)_
  - Done when: a card with only a front (a *draft*) is saved from the lock screen or the
    share sheet without opening a deck; drafts never come up in a study session until they
    have a back.
  - A draft lands in the last deck used; the capture form has a deck picker to change it. _(from chat)_
- **MUST**: As a learner at my desk, I want to open a deck as one scrollable page of whole cards, so that I can fill in drafts, edit and review cards, and write many cards in a row.
  - Done when: every card shows its front and back in full and is edited in place, with no
    pop-up or detail view; drafts are easy to spot; at the bottom I can add empty cards
    (e.g. ten) and fill them as I go.
- **MUST**: As a visual learner, I want images, formatted text (italic, bold, underline), audio and animated images in my cards, so that a card can show what words can't.
  - Formatting is typed as Markdown, with Ctrl+B / Ctrl+I / Ctrl+U as shortcuts
    ([ADR 0007](docs/adr/0007-content-model.md)).
- **COULD**: As a learner, I want to copy a link to a card (Ctrl+C or Cmd+C on a selected card when no text is selected), so that I can send it to a friend or to an AI to review or edit it.

- **MUST**: As a learner, I want to get a deleted card back, so that a slip costs nothing. _(from chat)_
  - Done when: Undo is offered right after deleting, and Recently Deleted lists deleted cards
    for 30 days, each restored with a tap.
- **MUST**: As a learner at my desk, I want to write cards one after another without hunting for buttons. _(from chat)_
  - Done when: a deck page always ends with one empty card; writing in it makes a card and a
    new empty one follows; Return goes from the front to the back; Done or a drag down hides
    the keyboard.

### 4.3 Organising decks

- **MUST**: As a learner, I want one level of decks, no decks inside decks, so that every deck is one tap from the start. _(from chat)_
  - Done when: the iPhone lists every deck on one page and offers no sub-decks; sub-decks made
    before become decks of their own with all their cards. (The core still stores a parent, so
    collections from before keep syncing.)

### 4.4 Sync and devices

- **MUST**: As a learner, I want my cards on all my devices and usable offline, so that I can study anywhere. _(from chat)_
- **MUST**: As a learner, I want a web app hosted on my own Linux server at home, so that I can reach my cards from any browser. _(from chat)_

### 4.5 AI and integrations

- **MUST**: As a learner, I want to connect an AI (Claude Code, Codex, Ollama) to my cards through MCP, so that it can do the tedious work for me.
  - Done when the AI can:
    - create cards
    - fill in or edit cards (e.g. all drafts of a deck)
    - review existing cards
    - check whether a word or card already exists
    - delete cards
    - move and reorganise cards and decks
    - answer questions about my progress

    More may follow.

### 4.6 Progress and stats

- …

## 5. Wishes and dreams

<!-- No priority, no justification needed. Ideas, feelings, "wouldn't it be cool if…".
     Promote them to section 4 once they become concrete. -->

- Wouldn't it be cool if I could take a picture, a short video or an audio clip (e.g. of a
  movie or a book) and send it right into the app as a card draft?
- Wouldn't it be cool to have a Claude plugin with MCP that plays out real-world situations
  where the AI uses the words I'm learning, or makes me want to say them?
- Wouldn't it be cool to bulk-import decks from other flashcard apps, ideally through a
  standard format, so other tools can integrate easily?
- App notifications would be nice.

## 6. Non-goals

<!-- What Cardarang deliberately will NOT do, and why. This list protects
     simplicity as much as the use cases do. -->

- **No plugin system.** The app should be good enough not to need one. _(from chat)_
- **No gamification:** no XP, levels or badges. _(from chat)_
- **No onboarding tour or starter decks.** _(from chat)_
- **No timers, ambient sounds or mini-games.** _(from chat)_
- **No pop-up windows.** For example, stats never open in a separate window. _(from chat)_
- **No Hard and Easy buttons by default.** Two grades are enough
  ([ADR 0004](docs/adr/0004-binary-grading.md)). _(from chat)_

## 7. Inspiration

<!-- What to steal and what to avoid, with screenshots in docs/inspiration/.
     Be specific: "the way X does Y", not just "X is nice". -->

| App | Steal | Avoid |
|---|---|---|
| Flashcard Hero | the answer half of the card covered until tapped (see Open questions) … | … |
| Ebbinghaus (iOS) | its simplicity … | … |
| Cram / Deckster | the swipe zones on the card _(from chat)_ | the navigation and the add-card flow _(from chat)_ |
| Recall | … | the cluttered dashboard, Focus Timer, buttons that move _(from chat)_ |
| Anki | the scheduling algorithm (FSRS) | the UI, the pop-up windows, the paid iOS app _(from chat)_ |
| … | | |

## 8. Look and feel

<!-- Words, not pixels: the mood, colours, typography, motion, sounds, haptics.
     E.g. "calm, paper-like, playful, dense, airy, native, branded…" -->

- Mood: …
- Colours: …
- Typography: …
- Motion: minimal animation.
- Platform: native look on each platform.
- The covered answer is a yellow sticky note with a strip of tape, peeled off by a tap. _(from chat)_
- Card text is left-aligned: the front is only as tall as its text, the back reads downward
  under it, the same in a deck and in a session. _(from chat)_
- A swipe needs a clear pull (about a third of the width), and both the threshold and the
  grade are felt as a haptic tap. _(from chat)_
- Example and sample cards are English and German only. _(from chat)_

## 9. Open questions

<!-- Anything undecided. Move the answer into the right section once decided. -->

- …
