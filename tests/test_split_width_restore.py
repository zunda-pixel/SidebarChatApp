import unittest
from verify import Journey, conversation_name


class ResizablePane(Journey):
    def __init__(self, fail_after_resize=False):
        self.width = 399
        self.settle = 0
        self.minimum_reached = False
        self.fail_after_resize = fail_after_resize

    def wait(self, name, predicate):
        def entry(label, role, width=0, x=0):
            return dict(label=label, role=role, frame=dict(x=x, y=100, width=width, height=40))
        return predicate([entry('Chat', 'StaticText'), entry('Item 1', 'StaticText', x=280),
                          entry(conversation_name(5), 'Button'),
                          entry(conversation_name(5), 'StaticText', width=self.width)])

    def tap(self, frame):
        pass

    def run(self, command, start, end, *options):
        assert command == 'swipe'
        delta = float(end.split(',')[0]) - self.width
        travel = max(0, abs(delta) - 10)
        self.width = max(280, self.width + (travel if delta > 0 else -travel))
        if self.width == 280:
            self.minimum_reached = True
            if self.fail_after_resize:
                self.fail_after_resize = False
                raise RuntimeError('Interrupted after changing the pane width')


class SplitWidthRestorationTests(unittest.TestCase):
    def test_restores_the_layout_after_checking_the_minimum(self):
        pane = ResizablePane()
        pane.verify_split_minimum_width()
        self.assertTrue(pane.minimum_reached)
        self.assertEqual(pane.width, 399)

    def test_restores_the_layout_when_the_check_is_interrupted(self):
        pane = ResizablePane(fail_after_resize=True)
        with self.assertRaisesRegex(RuntimeError, 'Interrupted'):
            pane.verify_split_minimum_width()
        self.assertEqual(pane.width, 399)
