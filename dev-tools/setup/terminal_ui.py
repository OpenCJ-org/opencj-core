"""Line-oriented presentation for the setup wizard on an SSH terminal."""

from contextlib import contextmanager
from enum import Enum
import os
import shutil
import sys
import textwrap
import threading
import time


def accent(text, code, *, stream=None):
    stream = sys.stdout if stream is None else stream
    if not text or not stream.isatty() or 'NO_COLOR' in os.environ or os.environ.get('TERM') == 'dumb':
        return text
    return f'\033[{code}m{text}\033[0m'


def columns():
    # Cap prose length on wide terminals and let narrow SSH windows wrap naturally.
    return max(16, min(88, shutil.get_terminal_size().columns))


def heading(title, *, context='', important=False):
    width = columns()
    label = f'{context}  /  {title}' if context else title
    label = textwrap.fill(label, width=width, break_long_words=False, break_on_hyphens=False)
    color = '1;33' if important else '1;36'
    print('\n' + accent('=' * width, color) + '\n' + accent(label, color), flush=True)


class ServerSection(Enum):
    CONNECTION = 'Server details and connection'
    DATABASE = 'Database and migration'
    FILES = 'Game files, maps and downloads'
    ACCESS = 'Player access and startup'
    DISCORD = 'Discord integration'
    MAINTENANCE = 'Backups and database maintenance'

    def show(self, server):
        sections = list(ServerSection)
        position = sections.index(self) + 1
        heading(self.value, context=f'{server}  /  Section {position}/{len(sections)}')


def subheading(title):
    text = textwrap.fill(title, width=columns(), initial_indent='  --- ', subsequent_indent='      ',
                         break_long_words=False, break_on_hyphens=False)
    print('\n' + accent(text, '1'), flush=True)


def note(text):
    lines = [textwrap.fill(line, width=columns(), initial_indent='  ', subsequent_indent='  ',
                           break_long_words=False, break_on_hyphens=False) for line in text.split('\n')]
    print('\n'.join(lines), flush=True)


def command(text):
    # Keep shell quoting and continuation backslashes intact when copied from SSH.
    print('\n' + text, flush=True)


# Quiet operations get one updating line in an interactive terminal.
PROGRESS_INTERVAL_SECONDS = 1
# Clears what is left of the longer "Working..." text when the line is rewritten.
ERASE_TO_LINE_END = '\033[K'


def elapsed_text(started):
    minutes, seconds = divmod(int(time.monotonic() - started), 60)
    return f'{minutes}m {seconds:02d}s'


@contextmanager
def activity(label):
    """Show the label and, on a terminal, a running time that ends as "Done in" or "Stopped after".

    The final line must not look like a live counter: later steps without their own
    activity would otherwise appear to hang on the last number shown.
    """
    subheading(label)
    if not sys.stdout.isatty() or os.environ.get('TERM') == 'dumb':
        yield
        return

    started = time.monotonic()
    finished = threading.Event()
    outcome = {'failed': False}

    def show_elapsed():
        displayed = False
        while not finished.wait(PROGRESS_INTERVAL_SECONDS):
            print('\r  Working... ' + elapsed_text(started), end='', flush=True)
            displayed = True
        if displayed:
            result = 'Stopped after ' if outcome['failed'] else 'Done in '
            print('\r  ' + result + elapsed_text(started) + ERASE_TO_LINE_END, flush=True)

    reporter = threading.Thread(target=show_elapsed, daemon=True)
    reporter.start()
    try:
        yield
    except BaseException:
        outcome['failed'] = True
        raise
    finally:
        finished.set()
        reporter.join()


def option(word, description):
    prefix = '  ' + word.ljust(10) + '  '
    # Wrap before styling so invisible color sequences never affect alignment.
    row = textwrap.fill(description, width=columns(), initial_indent=prefix,
                        subsequent_indent=' ' * len(prefix), break_long_words=False, break_on_hyphens=False)
    print(row.replace(word, accent(word, '1'), 1), flush=True)


def question(label, default='', *, hidden=False):
    stream = sys.stderr if hidden else sys.stdout
    suffix = f' [{default}]' if default != '' else ''
    if not stream.isatty() or not sys.stdin.isatty():
        return label + suffix + ': '

    width = columns()
    lines = textwrap.wrap(label, width=max(12, width - 4), break_long_words=False,
                          break_on_hyphens=False)
    prompt = '\n' + accent('?', '1;36', stream=stream) + ' ' + '\n  '.join(lines)
    if suffix and len(lines[-1]) + len(suffix) + 4 > width:
        prompt += '\n '
    return prompt + accent(suffix, '1;32', stream=stream) + ': '


def warning(text):
    message = textwrap.fill(text, width=columns(), initial_indent='! ', subsequent_indent='  ',
                            break_long_words=False, break_on_hyphens=False)
    print(accent('! ', '1;33') + message[2:], flush=True)


def success(text):
    print(accent('[ok] ', '1;32') + text, flush=True)
