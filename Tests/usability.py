"""APlus 2.3 command tests use a private library and generated sample inputs."""
import unittest
import json
import zipfile
from pathlib import Path
import cli


class Usability(unittest.TestCase):
    setUp = cli.PlanTests.setUp
    invoke = cli.PlanTests.invoke
    call = cli.PlanTests.call
    batch = cli.PlanTests.batch
    task = cli.PlanTests.task

    def delivery(self):
        self.call('project','--start','2026-12-14')
        self.batch([dict(op='add',title='备料'),dict(op='add',title='装配',duration=2,pred=1),
                    dict(op='add',title='联调',duration=2,pred=2),dict(op='add',title='交付',pred=3),
                    dict(op='add',title='包装',duration=3)])

    def test_moving_origin_and_independent_tasks(self):
        self.delivery()
        report=self.call('update',1,'--start','2026-12-11')
        self.assertEqual((report['start'],report['end']),('2026-12-11','2026-12-18'))
        self.assertEqual((self.task(5)['start'],self.task(5)['end']),('2026-12-14','2026-12-16'))
        self.assertEqual(self.call('update',1,'--start','auto')['start'],'2026-12-14')
        self.call('add','--title','提前','--start','2026-11-30')
        self.assertEqual(self.call('delete',6)['start'],'2026-12-14')
        self.call('project','--shift',2)
        self.assertEqual(self.task(5)['start'],'2026-12-16')

    def test_project_defaults_do_not_move_manual_dates(self):
        self.call('add','--title','提前备料','--start','2026-12-10')
        self.call('add','--title','套件','--pred','1FS')
        self.call('add','--title','尚未指定')
        result=self.call('project','--start','2026-12-15')
        self.assertEqual(result['start'],'2026-12-10')
        self.assertEqual([t['start']for t in self.call('list')['tasks']],['2026-12-10','2026-12-11','2026-12-15'])

    def test_preserving_dates_does_not_drift_along_a_chain(self):
        path=self.folder/'交接.xlsx'
        rows=[('任务名称','工期','开始日期','结束日期','前置任务'),
              ('首件',5,'2026-04-14','2026-04-18',''),
              ('打样',3,'2026-04-21','2026-04-23','1FS'),
              ('试装',3,'2026-04-24','2026-04-28','2FS'),
              ('交付',1,'2026-04-29','2026-04-29','3FS')]
        data=''.join('<row r="%d">'%i+''.join('<c r="%s%d" t="str"><v>%s</v></c>'%(col,i,v) for col,v in zip('ABCDE',r))+'</row>' for i,r in enumerate(rows,1))
        with zipfile.ZipFile(path,'w') as book:
            book.writestr('xl/workbook.xml','<workbook xmlns:r="rel"><sheets><sheet name="交接" r:id="a"/></sheets></workbook>')
            book.writestr('xl/_rels/workbook.xml.rels','<Relationships><Relationship Id="a" Type="r/worksheet" Target="worksheets/a.xml"/></Relationships>')
            book.writestr('xl/worksheets/a.xml','<worksheet><sheetData>'+data+'</sheetData></worksheet>')
        result=self.invoke('import',path,'--dry-run')
        self.assertEqual([(t['start'],t['end']) for t in result['tasks']],[r[2:4] for r in rows[1:]])
        self.assertEqual([t['id'] for t in result['tasks'] if t.get('fixedSource')],[1,2])
        self.assertEqual(result['dateDifferences'],1)

    def test_rest_day_choices_and_unchanged_file(self):
        self.delivery()
        before=self.path.read_bytes()
        result=self.call('update',5,'--start','2026-12-19',ok=False)
        self.assertEqual(result['code'],'nonworking_date')
        self.assertEqual([x['nonwork'] for x in result['options']],['task','project','next'])
        self.assertEqual([[y['id'] for y in x['linked']] for x in result['options']],[[],[4],[]])
        self.assertEqual(result['options'][0]['direct'][0]['end'],'2026-12-22')
        batch=self.batch([dict(op='update',id=5,start='2026-12-19'),dict(op='update',id=2,start='2026-12-20')],ok=False)
        self.assertEqual(len(batch['dates']),2)
        self.assertEqual(self.path.read_bytes(),before)
        self.call('update',5,'--start','2026-12-19','--nonwork','task')
        self.assertEqual(self.task(4)['start'],'2026-12-21')
        self.assertEqual(self.task(5)['extraDays'],['2026-12-19'])
        self.assertEqual(self.call('check')['calendar']['workdays'],[])
        self.call('update',5,'--extra-days','','--start','2026-12-19','--nonwork','project')
        self.assertEqual(self.task(4)['start'],'2026-12-19')
        self.assertEqual(self.call('check')['calendar']['workdays'],['2026-12-19'])

    def test_tracking_and_actual(self):
        self.call('add','--title','开发','--status','ongoing')
        self.assertIsNone(self.task(1)['progress'])
        self.call('update',1,'--progress',42)
        self.call('update',1,'--status','进行中','--blocked','等料')
        self.assertEqual(self.call('list','--status','受阻')['tasks'][0]['progress'],42)
        self.call('update',1,'--blocked','off','--remaining',4,'--asof','2026-12-15')
        self.assertEqual(self.task(1)['forecast'],'2026-12-18')
        self.call('update',1,'--status','已完成','--progress',42,ok=False)
        self.assertEqual(self.task(1)['progress'],42)
        self.call('update',1,'--status','已完成','--actual','2026-12-12')
        self.assertEqual(self.task(1)['progress'],100)
        self.assertIsNone(self.task(1)['remaining'])
        before=self.path.read_bytes()
        self.call('update',1,'--status','进行中',ok=False)
        self.assertEqual(self.path.read_bytes(),before)
        self.call('update',1,'--status','进行中','--actual','auto')
        self.assertIsNone(self.task(1)['actual'])
        self.assertEqual(self.call('check')['calendar']['workdays'],[])

    def test_pending_targets_and_mixed_calendars(self):
        self.batch([dict(op='add',title='老化',start='2026-12-11',duration=3,continuous=True,owner='林'),
                    dict(op='add',title='验收',pred=1,due='2026-12-12'),
                    dict(op='add',title='待定',start='pending',duration=100,owner='林'),
                    dict(op='add',title='下游',pred=3,owner='林')])
        self.assertEqual(self.task(1)['end'],'2026-12-13')
        self.assertEqual(self.task(2)['start'],'2026-12-14')
        self.assertEqual(self.task(2)['lateDays'],2)
        self.assertEqual(self.task(3)['scheduling'],'待排')
        self.assertEqual(self.task(4)['scheduling'],'待确认')
        self.assertIsNone(self.task(4)['start'])
        self.assertEqual(self.call('check')['end'],'2026-12-14')
        self.assertEqual(len(self.call('insights')['latest']),2)
        self.assertEqual(self.call('insights')['overlap'],[])
        self.call('update',3,'--start','auto')
        self.assertTrue(self.task(4)['start'])
        self.call('update',1,'--end','2026-12-20','--end-mode','move')
        self.assertEqual(self.task(1)['start'],'2026-12-18')

    def test_move_conflict_suggests_a_valid_finish(self):
        self.delivery()
        self.call('update',2,'--end','2026-12-18','--end-mode','move')
        before=self.task(2)
        result=self.call('update',2,'--end','2026-12-15','--end-mode','move',ok=False)
        self.assertIn('2026-12-16',result['error'])
        self.assertEqual(self.task(2),before)
        self.call('update',2,'--end','2026-12-16','--end-mode','move')
        self.assertEqual((self.task(2)['end'],self.task(2)['duration']),('2026-12-16',2))

    def test_buffer_and_links(self):
        self.batch([dict(op='add',title='打样'),dict(op='add',title='等待',pred='1FS+2'),
                    dict(op='add',title='缓冲',pred='1FS+2',buffer='1FS'),
                    dict(op='add',title='双约束',pred='1SS,1FF')])
        self.assertEqual(self.task(1)['successors'],[2,3,4])
        self.call('update',1,'--duration',2)
        self.assertEqual(self.task(2)['start'],'2026-12-11')
        self.assertEqual(self.task(3)['start'],'2026-12-10')
        self.call('update',1,'--duration',4)
        self.assertEqual(self.task(3)['start'],'2026-12-11')
        self.call('update',4,'--pred','1FS,1FS',ok=False)
        self.call('update',4,'--start','2026-12-14','--adjust-link','1FF')
        self.assertEqual(self.task(4)['pred'],'1SS, 1FF+2')

    def test_v4_workbook_roundtrip(self):
        self.batch([dict(op='add',title='长测',continuous=True,status='进行中',blocked='等料',duration=5,start='2026-12-04'),
                    dict(op='add',title='收尾',pred='1FS+2',buffer='1FS',due='2026-12-09'),
                    dict(op='add',title='待定',start='pending'),
                    dict(op='add',title='验收',pred=3)])
        path=self.folder/'往返.xlsx'
        self.call('export',path)
        self.assertEqual(self.invoke('import',path,'--dry-run')['tasks'],self.call('list')['tasks'])
        self.assertEqual(self.call('merge',path,'--dry-run')['changes'],[])
        self.call('export',path,'--external','--force')
        with zipfile.ZipFile(path) as z:
            self.assertNotIn('等料',z.read('xl/worksheets/sheet1.xml').decode())

    def test_headers_aliases_and_wbs(self):
        path=self.folder/'排期.tsv'
        path.write_text("WBS 编号\t任务阶段 / 任务名称\t牵头人\t前置节点\t目标日\t状态\t任务描述\n"
                        "1\t准备\t\t\t\t\t\n1.1\t设计\t林\t\t2026-12-10\topen\t备注\n"
                        "\n1.10\t开发\t孙\t1.1SS, 1.1FF\t2026-12-14\tongoing\t\n2\t收尾\t\t1.10\t\t\t\n合计\n")
        result=self.invoke('import',path,'--dry-run')
        self.assertEqual(result['parents'],2)
        self.assertEqual(result['links'],3)
        self.assertEqual(result['tasks'][2]['pred'],'2SS, 2FF')
        self.assertEqual(result['tasks'][3]['pred'],'3FS')
        self.assertEqual(result['tasks'][1]['owner'],'林')
        self.assertEqual(result['tasks'][1]['note'],'备注')
        self.assertEqual(result['tasks'][1]['status'],'未关闭')
        self.assertEqual(result['tasks'][1]['scheduling'],'待排')
        self.assertEqual(result['tasks'][1]['due'],'2026-12-10')
        self.assertIsNone(result['tasks'][2]['progress'])

    def test_status_and_matching_template(self):
        path=self.folder/'同类.csv'
        path.write_text('任务名称,分派给,任务状态,进度\n编译,袁,已完成,42%\n')
        self.assertIn('冲突',self.invoke('import',path,'--dry-run',ok=False)['error'])
        result=self.invoke('import',path,'--columns','title,owner,status,progress','--resolve','status',
                           '--save-template','产线','--dry-run')
        self.assertEqual(result['tasks'][0]['progress'],100)
        path.write_text('分派给,进度,任务名称,任务状态\n袁,42%,编译,进行中\n')
        for flags in [[],['--template','产线']]:
            result=self.invoke('import',path,'--dry-run',*flags)
            self.assertEqual(result['template'],'产线')
            self.assertEqual(result['tasks'][0]['owner'],'袁')

    def test_times_levels_and_duplicates(self):
        path=self.folder/'层级.csv'
        path.write_text('任务名称,大纲级别,开始时间,完成时间,工期,前置任务\n'
                        '原型,1,2026-12-07 08:00,2026-12-07 17:00,1,\n'
                        '交付,2,2026-12-07 17:00,2026-12-07 17:00,0,1\n'
                        '联调,2,2026-12-08 08:00,2026-12-08 12:00,0.5,"1FS,1FS"\n')
        data=self.invoke('import',path,'--dry-run','--dates','source')
        self.assertEqual(data['sameTimeLinks'],1)
        self.assertEqual(data['tasks'][1]['end'],'2026-12-07')
        self.assertEqual(data['tasks'][2]['source']['duration'],'0.5')
        self.assertEqual(data['links'],2)
        path.write_text('任务名称,大纲级别\n启动,1\n验收,3\n')
        self.assertIn('第 3 行',self.invoke('import',path,'--dry-run',ok=False)['error'])


    def test_unknown_progress_actual_and_pending_transitions(self):
        self.call('add','--title','交付','--start','pending','--status','on-going')
        self.call('add','--title','后续','--pred','1')
        info=self.call('check')
        self.assertEqual(info['pendingCount'],2)
        self.assertIsNone(info['end'])
        self.assertEqual(self.call('insights')['latest'],[])
        self.assertIsNone(self.task(1)['progress'])
        book=self.folder/'待排.xlsx'
        self.call('export',book)
        self.assertEqual(self.invoke('import',book,'--dry-run')['tasks'],self.call('list')['tasks'])
        self.assertFalse(self.call('merge',book,'--dry-run')['changes'])
        result=self.call('update',1,'--start','auto','--actual','2026-12-12')
        self.assertEqual(result['impact']['counts']['linked'],1)
        self.assertEqual(self.task(1)['progress'],100)
        self.assertEqual(self.task(2)['start'],'2026-12-08')
        self.call('update',1,'--status','blocked',ok=False)
        self.call('update',1,'--status','已完成','--progress',1,ok=False)

    def test_rich_text_indent_and_suggested_sheet(self):
        book=self.folder/'带格式的导出.xlsx'
        with zipfile.ZipFile(book,'w') as z:
            z.writestr('xl/workbook.xml','<workbook xmlns:r="rel"><sheets><sheet name="说明" r:id="a"/><sheet name="任务" r:id="b"/></sheets></workbook>')
            z.writestr('xl/_rels/workbook.xml.rels','<Relationships><Relationship Id="a" Type="r/worksheet" Target="worksheets/a.xml"/><Relationship Id="b" Type="r/worksheet" Target="worksheets/b.xml"/></Relationships>')
            z.writestr('xl/sharedStrings.xml','<sst><si><t/><r><t>外壳</t></r><r><t>设计</t></r></si></sst>')
            z.writestr('xl/styles.xml','<styleSheet><cellXfs><xf/><xf><alignment indent="1"/></xf></cellXfs></styleSheet>')
            z.writestr('xl/worksheets/a.xml','<worksheet><sheetData><row><c t="inlineStr"><is><t>说明</t></is></c></row></sheetData></worksheet>')
            z.writestr('xl/worksheets/b.xml',
                '<worksheet><sheetData><row r="2"><c r="A2" t="str"><v>阶段 / 任务名称</v></c><c r="B2" t="str"><v>工期</v></c><c r="C2" t="str"><v>前置任务</v></c></row>'
                '<row r="3"><c r="A3" t="s"><v>0</v></c><c r="B3" t="str"><v>1 个工作日?</v></c></row>'
                '<row r="4"><c r="A4" t="inlineStr" s="1"><is><t/><r><t>验证</t></r></is></c><c r="B4" t="str"><v>约3天自然日</v></c><c r="C4" t="str"><v>外壳设计</v></c></row>'
                '<row r="5"><c r="A5" t="str"><v>备注</v></c></row></sheetData><mergeCells><mergeCell ref="A5:C5"/></mergeCells></worksheet>')
        data=self.invoke('import',book,'--dry-run')
        self.assertEqual(self.invoke('import',book,'--sheets')['recommended'],'任务')
        self.assertEqual([t['title']for t in data['tasks']],['外壳设计','验证'])
        self.assertEqual((data['parents'],data['links']),(1,1))
        self.assertTrue(data['tasks'][1]['continuous'])
        self.assertEqual(data['tasks'][0]['source']['duration'],'1 个工作日?')
        self.assertIn(5,data['skippedRows'])

    def test_nonstandard_headers_and_repeat_numbers(self):
        src=self.folder/'自由列.tsv'
        src.write_text('交接内容\t工位分配\n打样\t甲\n包装\t乙\n')
        self.invoke('import',src,'--header',1,'--columns','title,owner','--save-template','交接','--dry-run')
        src.write_text('工位分配\t交接内容\n甲\t打样\n乙\t包装\n')
        mapped=self.invoke('import',src,'--dry-run')
        self.assertEqual(mapped['template'],'交接')
        self.assertEqual(mapped['tasks'][1]['title'],'包装')
        src.write_text('No.\t工作包\t截止日\n1\t打样\t2026-12-09\n1\t包装\t2026-12-12\n')
        result=self.invoke('import',src,'--dates','source','--dry-run')
        self.assertEqual(len(set(t['id']for t in result['tasks'])),2)
        self.assertEqual(result['tasks'][1]['source']['number'],'1')
        self.assertTrue(any('重复'in x for x in result['warnings']))

    def test_duplicate_wbs_children_need_unambiguous_parents(self):
        path=self.folder/'序号.tsv'
        path.write_text('WBS\t工作项\n1\t组\n1.1\t准备\n1.1\t评审\n1.1.1\t发布\n1.2\t记录\n')
        self.invoke('import',path,'--dry-run',ok=False)
        r=self.invoke('import',path,'--dry-run','--dates','source')
        by_name={t['title']:t for t in r['tasks']}
        self.assertEqual(r['parents'],3)
        self.assertEqual(by_name['评审']['parentId'],by_name['组']['id'])
        self.assertIsNone(by_name['发布']['parentId'])
        self.assertEqual(by_name['评审']['source']['number'],'1.1')
        self.assertTrue(any('不唯一' in w for w in r['warnings']))

    def test_traditional_and_bilingual_sheet_headers(self):
        src=self.folder/'進度.tsv'
        src.write_text('項目序號\t項目事項\t負責人\t工期(天)\t预估开始时间\t预估完成日期\t前置任务\n'
                       '1\t首版\t陈\t3\t2026-12-14\t2026-12-16\t1\n'
                       '1.1\t试装\t吴\t1\t2026-12-17\t2026-12-17\t1,1.1\n')
        self.assertIn('引用自己',self.invoke('import',src,'--dry-run',ok=False)['error'])
        report=self.invoke('import',src,'--dry-run','--dates','source')
        self.assertEqual((report['parents'],report['links']),(1,1))
        self.assertEqual(report['tasks'][1]['source']['pred'],'1,1.1')
        phase,child=report['tasks']
        self.assertEqual((phase['owner'],phase['source']['end']),('陈','2026-12-16'))
        self.assertEqual((phase['start'],phase['end']),(child['start'],child['end']))
        self.assertEqual((phase['phaseSummary']['duration'],child['end']),(1,'2026-12-17'))
        self.path=self.folder/'進度.aproj'
        self.invoke('import',src,self.path,'--dates','source')
        self.call('dissolve-phase',1)
        original,child=self.task(1),self.task(2)
        self.assertEqual((original['start'],original['end'],original['duration']),('2026-12-14','2026-12-16',3))
        self.assertEqual((child['parentId'],child['end']),(None,'2026-12-17'))
        src.write_text('Item 序列\tActivity 关键活动\tDuration 时间(Days)\tDRI 负责人\tStatus 状态\n'
                       '1\t评审\t4\t朱\tOn-going\n')
        t=self.invoke('import',src,'--dry-run')['tasks'][0]
        self.assertEqual((t['title'],t['duration'],t['owner'],t['status']),('评审',4,'朱','进行中'))

    def test_mixed_status_and_progress(self):
        src=self.folder/'状态与百分比.tsv'
        src.write_text('任务名称\t完成状态\n供料\tDone\n试装\t80.0%\n发布\t待反馈\n')
        tasks=self.invoke('import',src,'--dry-run')['tasks']
        self.assertEqual([(t['status'],t['progress'])for t in tasks],[('已完成',100),('进行中',80),('待反馈',None)])
        self.assertEqual(tasks[1]['source']['status'],'80.0%')

    def test_suggested_durations_and_pending_anchors(self):
        src=self.folder/'前置条件.tsv'
        src.write_text('编号\t任务\t前置条件\t建议工期(工作日)\t开始日期\t排期边界\n'
                       'D01\t初样\t\t2\t待排\t等料\nD02\t装配\tD01\t3\t\t\n'
                       'D03\t交付\t\t0\t\t\nD04\t填写\t\t1\t\t\n')
        data=self.invoke('import',src,'--dry-run')
        self.assertEqual(data['links'],1)
        self.assertEqual(data['pendingCount'],3)
        self.assertEqual(data['tasks'][0]['note'],'等料')
        self.assertEqual(data['tasks'][1]['duration'],3)
        self.assertEqual(data['tasks'][1]['scheduling'],'待确认')
        self.assertEqual(self.invoke('import',src,'--dates','source','--dry-run')['pendingCount'],4)

    def test_incomplete_references_and_conflicting_sources(self):
        src=self.folder/'协作.tsv'
        src.write_text('任务编号\t任务名称\t前置任务\t进展\t实际完成时间\t开始日期\t结束日期\n'
                       'T01\t打样\t\tOpen\t2026-12-12\t2026-12-14\t2026-12-10\n'
                       'T02\t验证\tT01（同日启动SS）\tOn-Going\t\t\t\n'
                       'T03\t验收\tT99\t待开始\t\t\t\n')
        self.invoke('import',src,'--dry-run',ok=False)
        data=self.invoke('import',src,'--dates','source','--resolve','status','--dry-run')
        first,second,third=data['tasks']
        self.assertEqual(first['source']['actual'],'2026-12-12')
        self.assertEqual(first['status'],'未关闭')
        self.assertIsNone(first['actual'])
        self.assertIsNone(first['start'])
        self.assertEqual(second['pred'],'1SS')
        self.assertEqual(second['scheduling'],'待确认')
        self.assertEqual(third['source']['pred'],'T99')
        self.assertIsNone(third['start'])
        done=self.invoke('import',src,'--dates','source','--resolve','actual','--dry-run')
        self.assertEqual(done['tasks'][0]['actual'],'2026-12-12')

    def test_compound_header_and_scoped_days(self):
        src=self.folder/'多行表头.tsv'
        src.write_text('任务\t计划\t\t实际\n名称\t开始时间\t完成时间\t完成时间\n开发\t2026-12-07\t2026-12-10\t2026-12-12\n验证\t2026-12-11\t2026-12-11\t\n')
        data=self.invoke('import',src,'--from-row',3,'--to-row',3,'--dry-run')
        self.assertEqual(data['imported'],1)
        self.assertEqual(data['tasks'][0]['actual'],'2026-12-12')
        self.assertEqual(data['tasks'][0]['end'],'2026-12-10')
        self.assertEqual(data['tasks'][0]['progress'],100)
        self.assertEqual(data['skippedRows'],[4])


    def test_collections_do_not_flood_recent_or_rewrite_files(self):
        self.call('add','--title','验收','--start','pending')
        paths=[self.folder/(n+'.aproj')for n in ('六月','七月')]
        for p in paths:p.write_bytes(self.path.read_bytes())
        before=self.invoke('recent')['projects']
        preview=self.invoke('collect','排期样本',*paths,'--dry-run')
        self.assertEqual((preview['count'],preview['tasks'],preview['saved']),(2,2,False))
        self.assertEqual(self.invoke('collections')['count'],0)
        bad=self.folder/'旧项目.aproj'
        bad.write_text('invalid')
        self.invoke('collect','排期样本',paths[0],bad,ok=False)
        self.assertEqual(self.invoke('collections')['count'],0)
        self.invoke('collect','排期样本',*paths)
        self.invoke('collect','排期样本',*paths)
        self.assertEqual(self.invoke('recent')['projects'],before)
        items=self.invoke('collections','--query','排期样本')['projects']
        self.assertEqual(len(items),2)
        self.assertTrue(all(p['opened'] is None and p['end']=='日期待排' for p in items))
        self.assertTrue(all(p.read_bytes()==self.path.read_bytes()for p in paths))
        self.assertEqual(self.invoke('history',paths[0])['count'],1)
        self.invoke('project',paths[0],'--name','试制')
        self.assertEqual(self.invoke('recent')['count'],2)
        self.assertEqual(self.invoke('collections','--query','试制')['count'],1)

if __name__=='__main__':
    unittest.main(verbosity=2)

