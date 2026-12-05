import csv
import os
import re

try:
    import openpyxl
except ImportError:
    import subprocess
    import sys
    subprocess.check_call([sys.executable, "-m", "pip", "install", "--quiet", "openpyxl>=3.1.0"])
    import openpyxl

from openpyxl import Workbook
from openpyxl.formatting.rule import FormulaRule, DataBarRule
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter
from openpyxl.worksheet.datavalidation import DataValidation


def xl_color(css_hex: str) -> str:
    value = css_hex.removeprefix("#").upper()
    if len(value) != 6:
        raise ValueError(f"Expected #RRGGBB, got: {css_hex}")
    return "FF" + value


XL_PRIMARY = xl_color("#70AD47")
XL_PRIMARY_DARK = xl_color("#548235")
XL_LIGHT = xl_color("#E2EFDA")
XL_WHITE = xl_color("#FFFFFF")
XL_TEXT = xl_color("#1A1A1A")
XL_BORDER = xl_color("#BFBFBF")
XL_GREEN_BG = xl_color("#C6EFCE")
XL_GREEN_FG = xl_color("#006100")
XL_YELLOW_BG = xl_color("#FFEB9C")
XL_YELLOW_FG = xl_color("#9C6500")
XL_RED_BG = xl_color("#FFC7CE")
XL_RED_FG = xl_color("#9C0006")
XL_GRAY = xl_color("#F2F2F2")

thin = Side(style="thin", color=XL_BORDER)
BORDER = Border(left=thin, right=thin, top=thin, bottom=thin)

MAT = "/Users/baymax/Documents/我的笔记/智能饮水瓶/.sheet-materials/20261205_190545"
OUTPUT = "/Users/baymax/Documents/我的笔记/智能饮水瓶/桌面健康助手-2026-12/项目跟踪任务清单.xlsx"


def read_csv(name):
    with open(os.path.join(MAT, name), encoding="utf-8", newline="") as f:
        rows = list(csv.reader(f))
    return rows[0], rows[1:]


task_header, tasks = read_csv("tasks.csv")
acc_header, accs = read_csv("acceptance.csv")

wb = Workbook()
wb.properties.title = "项目跟踪任务清单"
overview = wb.active
overview.title = "进度总览"
detail = wb.create_sheet("任务跟踪")
accept = wb.create_sheet("验收跟踪")


def title_bar(ws, text, last_col):
    ws.merge_cells(start_row=1, start_column=1, end_row=1, end_column=last_col)
    c = ws.cell(row=1, column=1, value=text)
    c.fill = PatternFill("solid", fgColor=XL_PRIMARY_DARK)
    c.font = Font(bold=True, size=14, color=XL_WHITE)
    c.alignment = Alignment(horizontal="center", vertical="center")
    ws.row_dimensions[1].height = 28


def header_row(ws, row, headers):
    for col, name in enumerate(headers, start=1):
        c = ws.cell(row=row, column=col, value=name)
        c.fill = PatternFill("solid", fgColor=XL_PRIMARY)
        c.font = Font(bold=True, color=XL_WHITE)
        c.alignment = Alignment(horizontal="center", vertical="center", wrap_text=True)
        c.border = BORDER
    ws.row_dimensions[row].height = 24


def body_style(ws, row, col, wrap=False, center=False):
    c = ws.cell(row=row, column=col)
    c.border = BORDER
    c.alignment = Alignment(
        horizontal="center" if center else "left",
        vertical="center",
        wrap_text=wrap,
    )
    c.font = Font(color=XL_TEXT, size=10)
    return c


# ---------- 任务跟踪 ----------
# 锚点：第1行标题、第2行表头、第3~(2+N)行数据
T_HEAD = 2
T_START = 3
T_END = T_START + len(tasks) - 1
detail_headers = ["序号", "阶段", "周次", "工作包", "主责", "配合", "完成标准", "依赖", "状态", "进度", "验收关联", "完成日期", "备注 / 风险"]
title_bar(detail, "桌面健康助手 Demo · 项目跟踪任务清单", len(detail_headers))
header_row(detail, T_HEAD, detail_headers)


def week_text(stage):
    m = re.search(r"第\s*(\d+)(?:\s*[–-]\s*(\d+))?\s*周", stage)
    if not m:
        return ""
    return m.group(1) + ("–" + m.group(2) if m.group(2) else "")


def acceptance_link(work):
    if "喝水判定" in work or "四路实测" in work:
        return "喝水10次"
    if "坐姿判定" in work or "提醒排队" in work:
        return "坐姿6轮"
    if "语音四来源" in work:
        return "换声音"
    if "八页界面" in work:
        return "换声音 / 断网"
    if "断网" in work:
        return "断网可用"
    return ""


for i, row in enumerate(tasks):
    r = T_START + i
    stage, work, owner, standard, dep = row[:5]
    values = [
        f"T{i+1:02d}", stage, week_text(stage), work, owner, "",
        standard, dep, "未开始", None, acceptance_link(work), None, "",
    ]
    for col, value in enumerate(values, start=1):
        body_style(detail, r, col, wrap=col in (4, 7, 8, 13), center=col in (1, 3, 9, 10, 11, 12))
        detail.cell(row=r, column=col, value=value)
    detail.cell(row=r, column=10, value=f'=IF(I{r}="已完成",1,IF(I{r}="进行中",0.5,IF(I{r}="受阻",0.2,0)))')
    detail.cell(row=r, column=10).number_format = "0%"
    detail.cell(row=r, column=12).number_format = "YYYY-MM-DD"
    for col in (9, 10, 11, 12, 13):
        detail.cell(row=r, column=col).fill = PatternFill("solid", fgColor=XL_LIGHT)

status_dv = DataValidation(type="list", formula1='"未开始,进行中,已完成,受阻"', allow_blank=False)
status_dv.error = "请选择：未开始 / 进行中 / 已完成 / 受阻"
status_dv.errorTitle = "状态取值不合法"
detail.add_data_validation(status_dv)
status_dv.add(f"I{T_START}:I{T_END}")

detail.conditional_formatting.add(
    f"A{T_START}:M{T_END}",
    FormulaRule(formula=[f'$I{T_START}="已完成"'], fill=PatternFill("solid", fgColor=XL_GREEN_BG), font=Font(color=XL_GREEN_FG)),
)
detail.conditional_formatting.add(
    f"A{T_START}:M{T_END}",
    FormulaRule(formula=[f'$I{T_START}="进行中"'], fill=PatternFill("solid", fgColor=XL_YELLOW_BG), font=Font(color=XL_YELLOW_FG)),
)
detail.conditional_formatting.add(
    f"A{T_START}:M{T_END}",
    FormulaRule(formula=[f'$I{T_START}="受阻"'], fill=PatternFill("solid", fgColor=XL_RED_BG), font=Font(color=XL_RED_FG)),
)
detail.conditional_formatting.add(
    f"J{T_START}:J{T_END}",
    DataBarRule(start_type="num", start_value=0, end_type="num", end_value=1, color=XL_PRIMARY),
)

widths = {"A": 7, "B": 17, "C": 8, "D": 34, "E": 20, "F": 18, "G": 46, "H": 20, "I": 11, "J": 9, "K": 15, "L": 13, "M": 24}
for col, w in widths.items():
    detail.column_dimensions[col].width = w
detail.freeze_panes = f"D{T_START}"
detail.auto_filter.ref = f"A{T_HEAD}:M{T_END}"

# ---------- 验收跟踪 ----------
A_HEAD = 2
A_START = 3
A_END = A_START + len(accs) - 1
acc_headers = ["序号", "验收项", "主责", "配合", "判据（PRD 第三章）", "结果", "实测证据", "验收日期"]
title_bar(accept, "四项 Demo 验收 · 跟踪表", len(acc_headers))
header_row(accept, A_HEAD, acc_headers)

for i, row in enumerate(accs):
    r = A_START + i
    item, owner, support, standard = row[:4]
    values = [f"A{i+1:02d}", item, owner, support, standard, "未验收", "", None]
    for col, value in enumerate(values, start=1):
        body_style(accept, r, col, wrap=col in (2, 5, 7), center=col in (1, 6, 8))
        accept.cell(row=r, column=col, value=value)
    accept.cell(row=r, column=8).number_format = "YYYY-MM-DD"
    for col in (6, 7, 8):
        accept.cell(row=r, column=col).fill = PatternFill("solid", fgColor=XL_LIGHT)

result_dv = DataValidation(type="list", formula1='"未验收,通过,不通过"', allow_blank=False)
accept.add_data_validation(result_dv)
result_dv.add(f"F{A_START}:F{A_END}")
accept.conditional_formatting.add(
    f"A{A_START}:H{A_END}",
    FormulaRule(formula=[f'$F{A_START}="通过"'], fill=PatternFill("solid", fgColor=XL_GREEN_BG), font=Font(color=XL_GREEN_FG)),
)
accept.conditional_formatting.add(
    f"A{A_START}:H{A_END}",
    FormulaRule(formula=[f'$F{A_START}="不通过"'], fill=PatternFill("solid", fgColor=XL_RED_BG), font=Font(color=XL_RED_FG)),
)
accept_widths = {"A": 7, "B": 18, "C": 18, "D": 18, "E": 48, "F": 11, "G": 26, "H": 13}
for col, w in accept_widths.items():
    accept.column_dimensions[col].width = w
accept.freeze_panes = f"B{A_START}"
accept.auto_filter.ref = f"A{A_HEAD}:H{A_END}"

# ---------- 进度总览 ----------
# 锚点：第1行标题；第3行 KPI 名、第4行 KPI 值；第6行阶段表标题、第7行表头、第8~12行阶段；第14行验收标题、第15行表头、第16~19行验收
title_bar(overview, "项目进度总览 · 桌面健康助手 Demo", 8)
T_REF = f"'任务跟踪'!$I${T_START}:$I${T_END}"
W_REF = f"'任务跟踪'!$B${T_START}:$B${T_END}"
A_REF = f"'验收跟踪'!$F${A_START}:$F${A_END}"
A_ITEM_REF = f"'验收跟踪'!$B${A_START}:$B${A_END}"

for col, name in [(1, "任务总数"), (3, "已完成"), (5, "进行中"), (7, "完成率")]:
    c = overview.cell(row=3, column=col, value=name)
    c.font = Font(size=10, color=XL_PRIMARY_DARK, bold=True)
    c.alignment = Alignment(horizontal="center")
    c.fill = PatternFill("solid", fgColor=XL_LIGHT)
    overview.merge_cells(start_row=3, start_column=col, end_row=3, end_column=col + 1)

kpis = {
    1: f"=COUNTA('任务跟踪'!$D${T_START}:$D${T_END})",
    3: f'=COUNTIF({T_REF},"已完成")',
    5: f'=COUNTIF({T_REF},"进行中")',
    7: '=IF(OR(A4="",A4=0),"",C4/A4)',
}
for col, formula in kpis.items():
    overview.merge_cells(start_row=4, start_column=col, end_row=4, end_column=col + 1)
    c = overview.cell(row=4, column=col, value=formula)
    c.font = Font(bold=True, size=18, color=XL_PRIMARY_DARK)
    c.alignment = Alignment(horizontal="center", vertical="center")
    c.fill = PatternFill("solid", fgColor=XL_LIGHT)
overview["G4"].number_format = "0%"
overview.row_dimensions[4].height = 34

overview["A6"] = "按阶段进度"
overview["A6"].font = Font(bold=True, size=12, color=XL_PRIMARY_DARK)
header_row(overview, 7, ["阶段", "任务数", "已完成", "进行中", "完成率"])
stages = []
for row in tasks:
    if row[0] not in stages:
        stages.append(row[0])
S_START = 8
for i, stage in enumerate(stages):
    r = S_START + i
    overview.cell(row=r, column=1, value=stage)
    overview.cell(row=r, column=2, value=f"=COUNTIF({W_REF},A{r})")
    overview.cell(row=r, column=3, value=f'=COUNTIFS({W_REF},A{r},{T_REF},"已完成")')
    overview.cell(row=r, column=4, value=f'=COUNTIFS({W_REF},A{r},{T_REF},"进行中")')
    overview.cell(row=r, column=5, value=f'=IF(OR(B{r}="",B{r}=0),"",C{r}/B{r})')
    overview.cell(row=r, column=5).number_format = "0%"
    for col in range(1, 6):
        body_style(overview, r, col, center=col > 1)

overview["A14"] = "四项验收"
overview["A14"].font = Font(bold=True, size=12, color=XL_PRIMARY_DARK)
header_row(overview, 15, ["验收项", "结果", "主责", "", "", ""])
V_START = 16
for i, row in enumerate(accs):
    r = V_START + i
    overview.cell(row=r, column=1, value=f"={A_ITEM_REF}[{i+1}]" if False else row[1])
    overview.cell(row=r, column=2, value=f"=INDEX({A_REF},{i+1})")
    overview.cell(row=r, column=3, value=row[2])
    for col in range(1, 4):
        body_style(overview, r, col, wrap=col == 1, center=col > 1)

for col, w in {"A": 20, "B": 12, "C": 12, "D": 12, "E": 12, "F": 12, "G": 12, "H": 12}.items():
    overview.column_dimensions[col].width = w
overview.freeze_panes = "A3"

wb.save(OUTPUT)
print("saved:", OUTPUT)
print("sheets:", wb.sheetnames)
print("task rows:", len(tasks), "acceptance rows:", len(accs))
