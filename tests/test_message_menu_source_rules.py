import tempfile
import unittest
from pathlib import Path

from verify import source_rules


class MessageMenuSourceRulesTests(unittest.TestCase):
    def check_source(self, filename, source):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            app = root / 'SidebarChatApp'
            app.mkdir()
            for name in ('HomeViewController.swift', 'ChatListViewController.swift', 'ContactDetailViewController.swift'):
                (app / name).write_text('scrollView.topEdgeEffect.style = .soft\n')
            (app / filename).write_text(source)
            source_rules(root)

    def test_pane_snapshots_remain_forbidden(self):
        for method in ('snapshotView', 'resizableSnapshotView', 'drawHierarchy'):
            with self.subTest(method=method), self.assertRaisesRegex(RuntimeError, 'live conversation panes'):
                self.check_source('ChatSplitViewController.swift', f'view.{method}()')

    def test_only_cropped_menu_preview_has_an_exception(self):
        self.check_source('ChatMessageMenuPreview.swift', 'view.resizableSnapshotView()')
        for method in ('snapshotView', 'drawHierarchy'):
            with self.subTest(method=method), self.assertRaisesRegex(RuntimeError, 'live conversation panes'):
                self.check_source('ChatMessageMenuPreview.swift', f'view.{method}()')
