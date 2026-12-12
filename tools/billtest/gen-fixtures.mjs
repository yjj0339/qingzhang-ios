// 生成“仿支付截图”测试图（纯文字版面，只用于测试识别逻辑），再用 Edge 无头截图成 PNG
// 用法：node tools/billtest/gen-fixtures.mjs
import fs from 'fs';
import path from 'path';
import { execFileSync } from 'child_process';
import { pathToFileURL } from 'url';
import os from 'os';
const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'qz-edge-'));

const dir = path.resolve('tools/billtest/fixtures');
fs.mkdirSync(dir, { recursive: true });
const edge = 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe';

const css = `
*{margin:0;padding:0;box-sizing:border-box}
body{width:390px;height:844px;font-family:"Microsoft YaHei","PingFang SC",sans-serif;background:#ededed;color:#111;overflow:hidden}
.status{height:44px;display:flex;justify-content:space-between;padding:14px 28px 0;font-size:15px;font-weight:600}
.nav{height:44px;display:flex;align-items:center;justify-content:center;font-size:17px;position:relative}
.nav .back{position:absolute;left:14px;font-size:22px}
.card{background:#fff;margin:10px 0;padding:24px 20px}
.center{text-align:center}
.icon{width:48px;height:48px;border-radius:24px;background:#d9d9d9;margin:0 auto 10px}
.name{font-size:16px;margin-bottom:12px}
.big{font-size:38px;font-weight:700;letter-spacing:1px}
.rows{margin-top:28px}
.row{display:flex;font-size:14px;line-height:22px;margin:12px 0}
.row .k{width:92px;color:#888;flex:none}
.row .v{flex:1}
.list .item{display:flex;justify-content:space-between;padding:14px 18px;border-bottom:1px solid #eee;background:#fff}
.list .t{font-size:16px}
.list .s{font-size:12px;color:#999;margin-top:6px}
.list .a{font-size:17px;font-weight:500}
.sum{padding:10px 18px;font-size:13px;color:#666}
.btn{margin:60px auto 0;width:180px;height:44px;border-radius:8px;background:#e5e5e5;display:flex;align-items:center;justify-content:center;font-size:17px}
.ok{width:56px;height:56px;border-radius:28px;background:#9ad;margin:60px auto 16px}
.sms{margin:20px 14px;background:#fff;border-radius:16px;padding:14px 16px;font-size:16px;line-height:26px}
.order .line{display:flex;justify-content:space-between;font-size:14px;margin:12px 0}
`;
const status = `<div class="status"><span>9:41</span><span>5G 100%</span></div>`;
const page = (body, bg = '#ededed') => `<!DOCTYPE html><html><head><meta charset="utf-8"><style>${css}</style></head><body style="background:${bg}">${status}${body}</body></html>`;
const rows = (pairs) => `<div class="rows">${pairs.map(([k, v]) => `<div class="row"><span class="k">${k}</span><span class="v">${v}</span></div>`).join('')}</div>`;
const listItem = (t, s, a) => `<div class="item"><div><div class="t">${t}</div><div class="s">${s}</div></div><div class="a">${a}</div></div>`;

const F = [];
const add = (file, html, items) => F.push({ file, html, items });

add('wx_detail_meituan', page(`<div class="nav"><span class="back">‹</span>账单详情</div>
<div class="card center"><div class="icon"></div><div class="name">美团</div><div class="big">-35.00</div>
<div style="text-align:left">${rows([['当前状态', '支付成功'], ['支付时间', '2026年12月10日 12:31:08'], ['商品', '美团外卖订单-2612101231'],
  ['商户全称', '北京三快在线科技有限公司'], ['收单机构', '财付通支付科技有限公司'], ['支付方式', '零钱'], ['交易单号', '4200002871202612101234567890']])}</div></div>`),
  [{ cents: 3500, income: false, merchant: '美团', date: '2026-12-10 12:31', cat: 'food' }]);

add('wx_success_luckin', page(`<div class="ok"></div><div class="center" style="font-size:18px;color:#07c160">支付成功</div>
<div class="center name" style="margin-top:40px">瑞幸咖啡</div><div class="center big" style="font-size:44px">¥19.90</div><div class="btn">完成</div>`, '#fff'),
  [{ cents: 1990, income: false, merchant: '瑞幸咖啡', date: '2026-12-11 21:00', cat: 'drink' }]);

add('wx_detail_qr', page(`<div class="nav"><span class="back">‹</span>账单详情</div>
<div class="card center"><div class="icon"></div><div class="name">李记面馆</div><div class="big">-28.00</div>
<div style="text-align:left">${rows([['当前状态', '支付成功'], ['支付时间', '2026年12月9日 19:05:44'], ['收款方备注', '二维码收款'], ['支付方式', '零钱'], ['交易单号', '4200002999202612091905440001']])}</div></div>`),
  [{ cents: 2800, income: false, merchant: '李记面馆', date: '2026-12-09 19:05', cat: 'food' }]);

add('wx_redpacket', page(`<div class="nav"><span class="back">‹</span>账单详情</div>
<div class="card center"><div class="icon"></div><div class="name">微信红包-来自张三</div><div class="big">+88.00</div>
<div style="text-align:left">${rows([['当前状态', '已存入零钱'], ['收款时间', '2026年12月8日 20:00:01'], ['红包单号', '1000039901202612080000001']])}</div></div>`),
  [{ cents: 8800, income: true, merchant: '张三', date: '2026-12-08 20:00', cat: 'redpack' }]);

add('wx_transfer_out', page(`<div class="nav"><span class="back">‹</span>账单详情</div>
<div class="card center"><div class="icon"></div><div class="name">微信转账</div><div class="big">-200.00</div>
<div style="text-align:left">${rows([['当前状态', '对方已收钱'], ['转账说明', '转账'], ['转账时间', '2026年12月7日 10:22:33'], ['收款时间', '2026年12月7日 10:25:02'], ['转账单号', '1000050001202612071022330001']])}</div></div>`),
  [{ cents: 20000, income: false, date: '2026-12-07 10:22' }]);

add('wx_list', page(`<div class="nav"><span class="back">‹</span>账单</div>
<div class="sum">全部账单 ▾　　12月 ▾</div><div class="sum">支出 ¥1,234.56　　收入 ¥88.00</div>
<div class="list">${listItem('滴滴出行', '12月11日 08:42', '-23.50')}${listItem('扫二维码付款-给李记面馆', '12月10日 19:05', '-28.00')}
${listItem('美团', '12月10日 12:31', '-35.00')}${listItem('微信红包-来自张三', '12月8日 20:00', '+88.00')}</div>`),
  [{ cents: 2350, income: false, merchant: '滴滴', date: '2026-12-11 08:42', cat: 'traffic' },
   { cents: 2800, income: false, merchant: '李记面馆', date: '2026-12-10 19:05', cat: 'food' },
   { cents: 3500, income: false, merchant: '美团', date: '2026-12-10 12:31', cat: 'food' },
   { cents: 8800, income: true, merchant: '张三', date: '2026-12-08 20:00', cat: 'redpack' }]);

add('ali_detail_hema', page(`<div class="nav"><span class="back">‹</span>账单详情</div>
<div class="card center"><div class="icon"></div><div class="name">盒马鲜生</div><div class="big">-128.60</div><div style="color:#888;margin-top:8px">交易成功</div>
<div style="text-align:left">${rows([['支付时间', '2026-12-09 18:22:10'], ['付款方式', '余额宝'], ['商品说明', '盒马鲜生线上订单'], ['收单机构', '支付宝(中国)网络技术有限公司'],
  ['账单分类', '日用百货 ›'], ['标签和备注', '添加'], ['收款方全称', '上海盒马网络科技有限公司'], ['订单号', '20261209220014100123456789']])}</div></div>`, '#f5f5f5'),
  [{ cents: 12860, income: false, merchant: '盒马', date: '2026-12-09 18:22', cat: 'daily' }]);

add('ali_success', page(`<div class="ok" style="background:#1677ff"></div><div class="center" style="font-size:18px">支付成功</div>
<div class="center big" style="margin-top:30px;font-size:44px">¥45.00</div>
<div style="padding:0 30px">${rows([['收款方', '全家便利店'], ['付款方式', '花呗']])}</div><div class="btn">完成</div>`, '#fff'),
  [{ cents: 4500, income: false, merchant: '全家', date: '2026-12-11 21:00', cat: 'food' }]);

add('ali_list', page(`<div class="nav"><span class="back">‹</span>账单</div><div class="sum">支出 ¥180.10　收入 ¥0.86</div>
<div class="list">${listItem('哈啰单车', '交通出行 | 今天 08:10', '-1.50')}${listItem('盒马鲜生', '日用百货 | 12-09 18:22', '-128.60')}
${listItem('余额宝-收益发放', '投资理财 | 12-09 05:12', '+0.86')}${listItem('中国移动', '充值缴费 | 12-08 10:00', '-50.00')}</div>`, '#f5f5f5'),
  [{ cents: 150, income: false, merchant: '哈啰', date: '2026-12-11 08:10', cat: 'traffic' },
   { cents: 12860, income: false, merchant: '盒马', date: '2026-12-09 18:22', cat: 'daily' },
   { cents: 86, income: true, date: '2026-12-09 05:12', cat: 'invest' },
   { cents: 5000, income: false, merchant: '中国移动', date: '2026-12-08 10:00', cat: 'phone' }]);

add('ali_refund', page(`<div class="nav"><span class="back">‹</span>账单详情</div>
<div class="card center"><div class="icon"></div><div class="name">退款-美团外卖</div><div class="big">+35.00</div><div style="color:#888;margin-top:8px">退款成功</div>
<div style="text-align:left">${rows([['退款时间', '2026-12-10 15:00:12'], ['退款方式', '退回余额'], ['账单分类', '退款']])}</div></div>`, '#f5f5f5'),
  [{ cents: 3500, income: true, merchant: '美团', date: '2026-12-10 15:00', cat: 'refund' }]);

add('meituan_order', page(`<div class="nav"><span class="back">‹</span>订单详情</div>
<div class="card order"><div style="font-size:20px;font-weight:700;margin-bottom:14px">订单已完成</div>
<div style="font-size:16px;margin-bottom:16px">蜜雪冰城(春熙路店) ›</div>
<div class="line"><span>柠檬水 x2</span><span>¥8.00</span></div><div class="line"><span>打包费</span><span>¥1.00</span></div>
<div class="line"><span>配送费</span><span>¥2.50</span></div><div class="line"><span>优惠</span><span>-¥3.00</span></div>
<div class="line" style="font-size:16px;justify-content:flex-end"><span>实付 ¥8.50</span></div></div>
<div class="card order"><div class="line"><span>下单时间</span><span>2026-12-11 11:48:20</span></div><div class="line"><span>订单号</span><span>6012345678901234</span></div></div>`),
  [{ cents: 850, income: false, merchant: '蜜雪冰城', date: '2026-12-11 11:48', cat: 'drink' }]);

add('shop_order', page(`<div class="nav"><span class="back">‹</span>完成</div>
<div class="card order"><div style="font-size:18px;color:#e33;font-weight:700">已准时送达</div>
<div style="font-size:14px;color:#888;margin:6px 0 12px">您的订单已签收，可对快递员的服务进行评价</div>
<div style="font-size:16px;font-weight:600">晴园小区 3 栋 2 单元 1203 室 放门口</div><div style="font-size:14px;color:#888;margin-top:6px">小林 138****5678</div></div>
<div class="card order"><div style="font-size:17px;font-weight:700;margin-bottom:12px">暖町京东自营旗舰店</div>
<div style="display:flex;justify-content:space-between"><div style="font-size:15px">暖町毛线帽女冬保暖<br><span style="color:#999;font-size:13px">数量 x1</span></div>
<div style="text-align:right"><span style="font-size:13px">到手</span><span style="font-size:30px;font-weight:700">¥39</span><br><span style="color:#999;font-size:14px;text-decoration:line-through">¥45.9</span></div></div>
<div class="line" style="margin-top:18px"><span style="color:#888">实付款</span><span><span style="color:#e33">共减¥19.75</span>　合计<b style="font-size:20px">¥26.15</b></span></div>
<div class="line"><span style="color:#888">订单编号</span><span>370940200756613</span></div>
<div class="line"><span style="color:#888">下单时间</span><span>2026-12-10 20:15:33</span></div></div>`, '#fff'),
  [{ cents: 2615, income: false, merchant: '暖町', date: '2026-12-10 20:15' }]);

add('bank_sms', page(`<div class="nav">信息</div><div class="sms">【招商银行】您账户1234于12月11日12:30在瑞幸咖啡快捷支付19.90元，余额1,234.56元。</div>`, '#f2f2f7'),
  [{ cents: 1990, income: false, merchant: '瑞幸咖啡', date: '2026-12-11 12:30', cat: 'drink' }]);

const expect = [];
for (const f of F) {
  const html = path.join(dir, f.file + '.html');
  fs.writeFileSync(html, f.html);
  const png = path.join(dir, f.file + '.png');
  execFileSync(edge, ['--headless=new', '--disable-gpu', '--hide-scrollbars', '--force-device-scale-factor=3',
    '--window-size=390,844', `--user-data-dir=${profile}`, '--no-first-run', `--screenshot=${png}`, pathToFileURL(html).href], { stdio: 'ignore', windowsHide: true });
  const t0 = Date.now();
  while (!fs.existsSync(png) && Date.now() - t0 < 20000) Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 300);
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 500);
  fs.unlinkSync(html);
  expect.push({ file: f.file + '.png', items: f.items });
  console.log('ok', f.file, fs.statSync(png).size);
}
fs.writeFileSync(path.join(dir, 'expect.json'), JSON.stringify(expect, null, 1));
