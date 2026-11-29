import copy
import functools
import json
import threading
import unittest
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from playwright.sync_api import sync_playwright, expect


class QuietHandler(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


class WorkbenchTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        handler = functools.partial(QuietHandler, directory=str(Path('web').resolve()))
        cls.server = ThreadingHTTPServer(('127.0.0.1', 0), handler)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.url = f'http://127.0.0.1:{cls.server.server_port}'
        cls.playwright = sync_playwright().start()
        cls.browser = cls.playwright.chromium.launch()

    @classmethod
    def tearDownClass(cls):
        cls.browser.close()
        cls.playwright.stop()
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join()

    def setUp(self):
        self.page = self.browser.new_page(viewport={'width': 1440, 'height': 1000})
        self.errors = []
        self.page.on('pageerror', lambda error: self.errors.append(str(error)))
        self.state = json.loads(Path('web/state.json').read_text())

    def tearDown(self):
        self.page.close()
        self.assertEqual(self.errors, [])

    def visit(self, state=None):
        if state is not None:
            self.page.route('**/state.json', lambda route: route.fulfill(json=state))
        self.page.goto(self.url)
        expect(self.page.get_by_role('status')).to_contain_text('状态已读取')

    def fixture(self):
        state = copy.deepcopy(self.state)
        state.update(account='测试模拟账户', date='2026-11-27', asOf='2026-11-27 15:00', snapshot='test-snapshot', metrics=[1000000, 200000, 800000])
        state['positions'] = [{'name': f'测试证券{i}', 'code': f'{i:06}', 'quantity':100, 'value': 10000, 'weight':1, 'change':None, 'status':'正常'} for i in range(40)]
        state['alerts'] = [{'kind':'current', 'message':'测试当前风险已超限'}, {'kind':'forecast', 'message':'测试下一交易日指标可能超限'}]
        state['risk'].update(value=1200, status='数据过期', reason='等待更新，保留已有结果', asOf='2026-11-26 15:00', points=[{'date':'11-25','value':1000},{'date':'11-26','value':1200}])
        return state

    def test_unconfigured_workbench_is_honest(self):
        self.visit()
        expect(self.page.get_by_role('heading', name='组合工作台')).to_be_visible()
        expect(self.page.locator('header')).to_contain_text('可见数据截止时点')
        expect(self.page.locator('#risk')).to_contain_text('尚未配置')
        expect(self.page.locator('#positions')).to_contain_text('暂无数据')
        self.assertEqual(self.page.get_by_role('button', name='确认生成模拟订单').count(), 0)

    def test_details_edit_preserves_filter_scroll_and_positions(self):
        self.visit(self.fixture())
        self.page.get_by_label('筛选', exact=True).fill('测试证券')
        scroll = self.page.get_by_label('证券列表', exact=True)
        scroll.evaluate('(element) => element.scrollTop = 250')
        before = scroll.evaluate('(element) => element.scrollTop')
        visible_button = self.page.get_by_role('row').filter(has_text='测试证券5').get_by_role('button', name='详情')
        visible_button.click()
        self.page.get_by_role('button', name='编辑调整草稿').click()
        self.page.get_by_label('目标权重 / %').fill('12.5')
        self.page.get_by_role('button', name='保存草稿').click()
        expect(self.page.get_by_label('筛选', exact=True)).to_have_value('测试证券')
        self.assertEqual(scroll.evaluate('(element) => element.scrollTop'), before)
        expect(self.page.get_by_role('row').filter(has_text='测试证券5')).to_contain_text('10,000.00')
        self.page.get_by_role('button', name='预览确认').click()
        dialog = self.page.get_by_role('dialog')
        expect(dialog).to_contain_text('000005')
        expect(dialog).to_contain_text('12.50%')
        expect(dialog).to_contain_text('生成模拟订单，尚未成交')
        expect(dialog.get_by_role('button', name='确认生成模拟订单')).to_be_disabled()
        self.page.keyboard.press('Escape')
        expect(dialog).not_to_be_visible()
        expect(self.page.get_by_role('button', name='预览确认')).to_be_focused()

    def test_stale_missing_alerts_and_update_failure_preserve_results(self):
        self.visit(self.fixture())
        expect(self.page.get_by_label('风险关注')).to_contain_text('当前超限告警')
        expect(self.page.get_by_label('风险关注')).to_contain_text('预测超限预警')
        expect(self.page.locator('#risk')).to_contain_text('数据过期')
        expect(self.page.locator('#risk')).to_contain_text('1,200.00')
        expect(self.page.get_by_role('img')).to_be_visible()
        self.page.route('**/state.json', lambda route: route.fulfill(status=500, body='failed'))
        self.page.get_by_role('button', name='刷新状态').click()
        expect(self.page.get_by_role('status')).to_contain_text('执行失败')
        expect(self.page.locator('#risk')).to_contain_text('1,200.00')
        self.page.get_by_label('风险序列', exact=True).select_option(label='假设组合风险序列')
        expect(self.page.locator('#risk')).to_contain_text('暂无风险序列')
        self.page.get_by_label('查看', exact=True).select_option('watchlist')
        expect(self.page.locator('#positions')).to_contain_text('暂无数据')

    def test_update_in_progress_keeps_previous_results(self):
        self.visit(self.fixture())
        pending = []
        self.page.route('**/state.json', lambda route: pending.append(route))
        self.page.get_by_role('button', name='刷新状态').click()
        expect(self.page.get_by_role('status')).to_contain_text('更新中')
        expect(self.page.locator('#risk')).to_contain_text('1,200.00')
        expect(self.page.locator('#risk')).to_contain_text('2026-11-26 15:00')
        expect(self.page.get_by_role('button', name='刷新状态')).to_be_disabled()
        self.page.wait_for_timeout(100)
        pending[0].fulfill(json=self.fixture())
        expect(self.page.get_by_role('status')).to_contain_text('状态已读取')

    def test_normal_risk_is_explicit_and_missing_values_are_not_zero(self):
        state = self.fixture()
        state['alerts'] = []
        state['risk'].update(status='正常', reason='当前未超限')
        self.visit(state)
        expect(self.page.get_by_label('风险关注')).to_contain_text('正常')
        expect(self.page.get_by_role('row').filter(has_text='测试证券0')).to_contain_text('—')

    def test_blank_draft_fields_report_errors_inside_dialog(self):
        self.visit()
        self.page.get_by_role('button', name='新建调整草稿').click()
        self.page.get_by_label('证券代码', exact=True).fill('   ')
        self.page.get_by_label('方案名称', exact=True).fill('测试方案')
        self.page.get_by_label('目标权重 / %', exact=True).fill('10')
        self.page.get_by_role('button', name='保存草稿').click()
        expect(self.page.get_by_label('证券代码', exact=True)).to_be_focused()
        self.assertIn('非空', self.page.get_by_label('证券代码', exact=True).evaluate('(element) => element.validationMessage'))
        self.page.get_by_label('证券代码', exact=True).fill('000001')
        self.page.get_by_role('button', name='保存草稿').click()
        expect(self.page.get_by_role('dialog')).not_to_be_visible()
        expect(self.page.locator('#proposal-list')).to_contain_text('测试方案')

    def test_narrow_screen_and_keyboard_drawer(self):
        self.page.set_viewport_size({'width':390,'height':844})
        self.visit(self.fixture())
        self.assertLessEqual(self.page.evaluate('document.documentElement.scrollWidth'), 390)
        expect(self.page.get_by_label('风险关注')).to_be_visible()
        self.page.get_by_role('button', name='新建调整草稿').click()
        expect(self.page.get_by_role('dialog')).to_be_visible()
        self.page.keyboard.press('Escape')
        expect(self.page.get_by_role('button', name='新建调整草稿')).to_be_focused()


if __name__ == '__main__':
    unittest.main()
