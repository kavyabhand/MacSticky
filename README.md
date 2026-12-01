# MacSticky

MacSticky is a lightweight macOS sticky notes app built using SwiftUI and AppKit.  
It lives on the edge of your screen as a small deck of notes that slides out when you hover over it.

## Features

- Notes docked to any screen edge (top, bottom, left or right)
- Slide-out deck on hover, tucks away automatically
- Click a note to expand it into a full editor
- Rich text: fonts, sizes, bold, italic, underline, strikethrough
- Text colours, highlighter, bullet lists and tickable checklists
- Note colours, gradients and paper styles (plain, lined, grid, dots)
- Pin, duplicate and delete with undo
- Global shortcuts and menu bar access
- Lightweight and minimal (no CPU usage while idle)

## Preview

(Add a screen recording or GIF here later)

## How It Works

MacSticky keeps a small row of coloured tabs on the edge of your screen.  
Hovering over them slides out the deck, and clicking a note opens it in a larger editor.  
Notes are saved automatically to `~/Library/Application Support/MacSticky`.

## Installation

1. Clone the repository:
   git clone https://github.com/kavyabhand/MacSticky.git

2. Build and install:
   cd MacSticky && ./build.sh

3. The app is installed to /Applications and launched

## Usage

- Hover the tabs on the screen edge to open the deck
- Click a note to edit it, press Esc or ✕ to put it back
- Press ⌃⌥N to create a new note
- Press ⌃⌥S to show or hide the deck
- Use the menu bar icon to change the dock edge, note size and settings

## Tech Stack

- Swift
- SwiftUI
- AppKit

## Project Structure

- DeckController: Edge panel, hover handling and slide animations
- DeckViews: Collapsed tabs and the expanded deck
- NoteCard: Note previews shown in the deck
- ExpandedEditor: Large editor a note opens into
- RichText: Text editing, formatting and checklists
- FormatBar: Formatting toolbar and colour / font pickers
- Models: Note data model and storage
- Settings: Preferences and settings window

## Future Improvements

- Search functionality
- Drag to reorder notes
- iCloud sync
- Images in notes

## Contributing

Pull requests are welcome. For major changes, open an issue first.

## License

MIT License
