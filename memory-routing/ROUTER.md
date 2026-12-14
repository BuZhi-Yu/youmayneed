# Memory Router（唯一入口）

**只读这一页，然后只读匹配到的那个文件。** 不要扫描 `memory-bank/`，不要一次读多个项目。

下表路径**相对仓库根**（`you-may-need/`），存储区在 `memory-bank/`。

## 规则

1. 用「用户会怎么说」匹配一行；项目特定行优先于 `_general/`。
2. 命中后只读「读这个」列的**一个**文件；它明确点名的文件可以再读一个。
3. 项目已知但主题没命中：只读 `memory-bank/<project>/INDEX.md`，按里面的表选一个。
4. 项目未知：问项目名，不要列目录。
5. 完全没命中：按普通任务处理，不使用本记忆。
6. 写记忆后：更新对应项目的 `INDEX.md`；只有触发词/项目范围变了才改本文件，然后跑 `scripts/verify.ps1`。

## 路由表

| 用户会怎么说 / 关键词 | 读这个（只读一个） |
|---|---|

## 维护

- 新增项目：建 `memory-bank/<project-slug>/INDEX.md`，再在上表加一行。
- 新增主题：在 `memory-bank/<project>/` 建 `<topic>.md`，更新项目 `INDEX.md`；触发词变了才加路由行。
- 删除/合并：先更新项目 `INDEX.md` 和本表，再跑 `scripts/verify.ps1`。
