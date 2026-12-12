// Note text copied out of Orlin: no formatting tags or marks.
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/core/notes.dart';

void main() {
  test('tags and marks come off, the words and lists stay', () {
    const md = '## <u>**Files**</u>\n'
        'A <kw>file</kw> is a *named* sequence of ~~bits~~ bytes ⚑<!--flag: check-->\n'
        '- uses `open()` and [[Inodes]]\n'
        '* a star bullet with 2 * 3\n'
        '- [ ] read chapter\n'
        '- [x] lecture\n'
        '> quoted\n'
        '![{"w":300}](images/a.png)\n'
        '<center>middle</center>\n'
        '| a | b |';
    expect(plainNoteText(md),
        'Files\n'
        'A file is a named sequence of bits bytes \n'
        '- uses open() and Inodes\n'
        '* a star bullet with 2 * 3\n'
        '☐ read chapter\n'
        '☑ lecture\n'
        'quoted\n'
        'middle\n'
        '| a | b |');
  });

  test('pasting Orlin\'s own copy back brings the formatting back', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await NoteClipboard.copy('**bold** and <u>under</u>');
    expect(NoteClipboard.forPaste('bold and under'), '**bold** and <u>under</u>');
    expect(NoteClipboard.forPaste('something else'), 'something else');
  });
}
