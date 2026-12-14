/**
 * Client half: a right-sidebar page that renders the JSON produced by `/ymn status`.
 * Plain React.createElement — loaded as-is, no build step.
 */
window.__ModuleLoader__.load({
  id: 'you-may-need-dashboard',
  factory(require) {
    const React = require('react')
    const h = React.createElement
    const KIND = 'ymn'
    const TYPE_ID = 'you-may-need-dashboard'

    const border = '1px solid var(--dsw-alias-border, rgba(127,127,127,0.25))'
    const muted = 'var(--dsw-alias-text-secondary, rgba(127,127,127,0.9))'
    const accent = 'var(--dsw-alias-accent, #247bbf)'

    const styles = {
      root: { display: 'flex', flexDirection: 'column', gap: 12, padding: 12, height: '100%', overflow: 'auto', fontSize: 13, lineHeight: 1.5 },
      row: { display: 'flex', alignItems: 'center', gap: 8, flexWrap: 'wrap' },
      header: { display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 },
      button: { border: border, background: 'transparent', color: 'inherit', borderRadius: 6, padding: '2px 10px', cursor: 'pointer', font: 'inherit' },
      section: { border: border, borderRadius: 8, padding: 10, display: 'flex', flexDirection: 'column', gap: 8 },
      title: { fontWeight: 600, fontSize: 12, letterSpacing: 0.3, textTransform: 'uppercase', color: muted },
      pill: { borderRadius: 999, padding: '0 8px', fontSize: 12, border: border },
      pillBad: { color: '#c0392b' },
      card: { border: border, borderRadius: 8, padding: 8, display: 'flex', flexDirection: 'column', gap: 2 },
      tag: { border: border, borderRadius: 999, padding: '0 6px', fontSize: 11, color: muted },
      small: { fontSize: 12, color: muted },
      trigger: { fontSize: 12, color: muted, wordBreak: 'break-all' },
      pre: { border: border, borderRadius: 6, padding: 8, maxHeight: 240, overflow: 'auto', whiteSpace: 'pre-wrap', fontSize: 12, margin: 0 },
      link: { border: 'none', background: 'transparent', padding: 0, color: accent, cursor: 'pointer', font: 'inherit', textAlign: 'left' },
      error: { border: '1px solid #c0392b', borderRadius: 8, padding: 8, fontSize: 12, color: '#c0392b', whiteSpace: 'pre-wrap' },
      field: { border: border, background: 'transparent', color: 'inherit', borderRadius: 6, padding: '4px 6px', font: 'inherit', fontSize: 12, width: '100%', boxSizing: 'border-box' },
      list: { margin: '4px 0 0 18px', padding: 0 },
    }

    function Section(props) {
      return h('div', { style: styles.section },
        h('div', { style: styles.title }, props.title),
        props.children)
    }

    function Dashboard(services) {
      return function DashboardBody(props) {
        const [state, setState] = React.useState({ loading: true })
        const [preview, setPreview] = React.useState(null)
        const [filter, setFilter] = React.useState('all')
        const [importOpen, setImportOpen] = React.useState(false)
        const [busy, setBusy] = React.useState(false)
        const [probe, setProbe] = React.useState(null)
        const [importMsg, setImportMsg] = React.useState('')
        const [notice, setNotice] = React.useState('')
        const [editing, setEditing] = React.useState('')
        const [editMsg, setEditMsg] = React.useState('')
        const [editForm, setEditForm] = React.useState({ trigger: '', oneLine: '', notFor: '' })
        const [form, setForm] = React.useState({ source: '', trigger: '', oneLine: '', notFor: '', upstream: '', license: '', install: true })

        // 槽位通过 inject 回调把 sessionId 传进来；拿不到再退回 sessions 服务。
        const sessionId = React.useMemo(() => {
          const fromProps = props && (props.sessionId || (props.tab && props.tab.sessionId))
          if (fromProps) return fromProps
          const sessions = services.sessions
          if (!sessions) return undefined
          const raw = sessions.selected || sessions.current || sessions.active
          const value = typeof raw === 'function' ? raw() : raw
          return value && (value.sessionId || value.id)
        }, [props])

        const call = React.useCallback(async (line) => {
          const remote = services.remote
          if (!remote || !remote.commands || !sessionId) {
            const why = '没有可用的会话或命令服务（remote=' + Boolean(remote) +
              '，commands=' + Boolean(remote && remote.commands) + '，sessionId=' + Boolean(sessionId) + '）'
            throw new Error(why)
          }
          const result = await remote.commands.execute(sessionId, line, [])
          if (!result || !result.ok) {
            const error = result && result.error
            throw new Error('命令失败：' + (error ? (error.code || '') + ' ' + (error.message || '') : '未知错误'))
          }
          if (result.value === undefined) throw new Error('未知命令：' + line)
          // 真实形状：{ commandId, result: { kind, text } }
          const value = result.value
          const settled = value && value.result ? value.result : value
          const text = (settled && settled.text) || (typeof settled === 'string' ? settled : '')
          if (settled && settled.kind === 'error') throw new Error('命令返回错误：' + text)
          if (!text) throw new Error('命令没有返回文本：' + JSON.stringify(value).slice(0, 400))
          try {
            return JSON.parse(text)
          } catch (parseError) {
            throw new Error('返回不是 JSON：' + text.slice(0, 400))
          }
        }, [sessionId])

        const refresh = React.useCallback(() => {
          setState({ loading: true })
          call('/ymn status')
            .then((payload) => setState({ loading: false, data: payload }))
            .catch((error) => setState({ loading: false, error: error.message || String(error) }))
        }, [call])

        React.useEffect(() => { refresh() }, [refresh])

        const openFile = (relative) => {
          call('/ymn open ' + relative)
            .then((payload) => setPreview({ path: relative, text: payload && payload.ok ? payload.text : (payload && payload.error) || '读取失败' }))
            .catch((error) => setPreview({ path: relative, text: error.message || String(error) }))
        }

        const setField = (key) => (event) => {
          const next = Object.assign({}, form)
          next[key] = event.target.value
          setForm(next)
          if (key === 'source') setProbe(null)
        }

        const runProbe = () => {
          if (!form.source.trim()) return
          setBusy(true)
          setImportMsg('')
          call('/ymn probe ' + form.source.trim())
            .then((payload) => setProbe(payload))
            .catch((error) => setProbe({ ok: false, error: error.message || String(error) }))
            .then(() => setBusy(false))
        }

        const doImport = () => {
          setBusy(true)
          setImportMsg('')
          const triggers = form.trigger.split(/\r?\n/).map((line) => line.trim()).filter(Boolean).join('、')
          const payload = {
            source: form.source.trim(),
            trigger: triggers,
            oneLine: form.oneLine.trim(),
            notFor: form.notFor.trim(),
            upstream: form.upstream.trim(),
            license: form.license.trim(),
            install: Boolean(form.install),
          }
          call('/ymn import ' + JSON.stringify(payload))
            .then((result) => {
              if (result && result.ok) {
                setImportMsg('已导入：' + result.name + (result.installed ? '（并安装到 ~/.dsh/skills）' : ''))
                setProbe(null)
                setImportOpen(false)
                refresh()
              } else {
                setImportMsg('导入失败：' + ((result && result.error) || '未知错误'))
              }
            })
            .catch((error) => setImportMsg('导入失败：' + (error.message || String(error))))
            .then(() => setBusy(false))
        }

        const setEditField = (key) => (event) => {
          const next = Object.assign({}, editForm)
          next[key] = event.target.value
          setEditForm(next)
        }

        const saveTrigger = () => {
          const triggers = editForm.trigger.split(/\r?\n/).map((line) => line.trim()).filter(Boolean).join('、')
          const payload = {
            skill: editing,
            trigger: triggers,
            oneLine: editForm.oneLine.trim(),
            notFor: editForm.notFor.trim(),
          }
          setBusy(true)
          setEditMsg('')
          call('/ymn set-trigger ' + JSON.stringify(payload))
            .then((result) => {
              if (result && result.ok) {
                setEditMsg('已保存：' + result.skill)
                setEditing('')
                refresh()
              } else {
                setEditMsg('保存失败：' + ((result && result.error) || '未知错误'))
              }
            })
            .catch((error) => setEditMsg('保存失败：' + (error.message || String(error))))
            .then(() => setBusy(false))
        }

        const data = state.data
        const children = []

        const toggleRepo = () => {
          const next = state.data && state.data.repoEnabled === false ? 'on' : 'off'
          setBusy(true)
          setNotice('')
          call('/ymn repo ' + next)
            .then((result) => {
              setNotice('仓库已' + (result && result.repoEnabled ? '开启' : '关闭'))
              refresh()
            })
            .catch((error) => setNotice('切换失败：' + (error.message || String(error))))
            .then(() => setBusy(false))
        }

        const toggleGlobal = () => {
          const current = state.data && state.data.global
          const next = current && current.ok ? 'off' : 'on'
          setBusy(true)
          setNotice('')
          call('/ymn global ' + next)
            .then((result) => {
              if (result && result.ok === false) {
                setNotice('全局路由操作失败：' + (result.error || '未知原因'))
              } else {
                setNotice(next === 'on' ? '已启用全局路由' : '已移除全局路由')
              }
              refresh()
            })
            .catch((error) => setNotice('全局路由操作失败：' + (error.message || String(error))))
            .then(() => setBusy(false))
        }

        children.push(h('div', { key: 'header', style: styles.header },
          h('strong', null, 'you-may-need'),
          h('div', { style: styles.row },
            h('button', { style: styles.button, disabled: busy, onClick: toggleRepo },
              '仓库：' + (data && data.repoEnabled === false ? '关' : '开')),
            h('button', {
              style: styles.button,
              disabled: busy || Boolean(data && data.repoEnabled === false),
              onClick: toggleGlobal,
            }, (data && data.global && data.global.ok ? '全局路由：开' : '全局路由：关')),
            h('button', { style: styles.button, onClick: refresh }, state.loading ? '读取中…' : '刷新'))))

        if (notice) children.push(h('div', { key: 'notice', style: styles.small }, notice))

        if (state.error) children.push(h('div', { key: 'error', style: styles.error }, state.error))

        if (data && data.ok) {
          const repoOn = data.repoEnabled !== false
          children.push(h('div', { key: 'summary', style: styles.small }, repoOn
            ? data.counts.skills + ' 个 skill（路由 ' + data.counts.routes +
              (data.counts.extra ? ' · 其它库 ' + data.counts.extra : '') +
              ' · DSH 目录 ' + data.counts.catalog + '）· ' + data.counts.projects + ' 个项目 · ' + data.repo
            : data.counts.skills + ' 个 DSH 技能 · 仓库已关闭 · ' + data.repo))

          if (data.catalogError) {
            children.push(h('div', { key: 'catalogError', style: styles.small }, 'DSH 目录未读取：' + data.catalogError))
          }
          if (!repoOn) {
            children.push(h('div', { key: 'off', style: styles.small },
              '仓库已关闭：只显示 DSH 目录里的技能，不读 INDEX、记忆和健康检查。'))
          }

          if (repoOn) {
            const healthRows = data.health.map((check) => h('div', { key: check.id, style: styles.row },
              h('span', { style: Object.assign({}, styles.pill, check.ok ? null : styles.pillBad) }, check.ok ? 'OK' : 'FAIL'),
              h('span', null, check.label),
              h('span', { style: styles.small }, check.detail)))
            children.push(h(Section, { key: 'health', title: '健康' }, healthRows))
          }

          const visibleSkills = data.skills.filter((skill) => filter === 'all' || skill.source === filter)
          const sourceList = [['all', '全部'], ['repo', '本仓库']]
          if (data.counts.extra) sourceList.push(['extra', '其它库'])
          sourceList.push(['catalog', 'DSH 目录'])
          const sourceChips = sourceList.map((pair) => h('button', {
            key: pair[0],
            style: filter === pair[0] ? Object.assign({}, styles.button, { borderColor: accent, color: accent }) : styles.button,
            onClick: () => setFilter(pair[0]),
          }, pair[1]))

          const skillCards = visibleSkills.map((skill) => {
            const tags = []
            if (skill.source === 'catalog') tags.push('DSH 目录')
            if (skill.source === 'extra') tags.push(skill.group ? '其它库：' + skill.group : '其它库')
            if (skill.inRoutes === false) tags.push('未纳入路由')
            if (skill.modelInvocable === false) tags.push('模型不可见')
            const editable = skill.source === 'repo' && skill.inRoutes !== false
            const editingThis = editing === skill.skill
            const head = h('div', { style: styles.row },
              h('strong', null, skill.skill),
              skill.version ? h('span', { style: styles.small }, 'v' + skill.version) : null,
              skill.lines ? h('span', { style: styles.small }, skill.lines + ' 行') : null,
              ...tags.map((tag, position) => h('span', { key: 'tag' + position, style: styles.tag }, tag)),
              editable && !editingThis ? h('button', {
                key: 'editBtn',
                style: styles.link,
                onClick: () => {
                  setEditing(skill.skill)
                  setEditMsg('')
                  setEditForm({ trigger: skill.trigger || '', oneLine: skill.oneLine || '', notFor: skill.notFor || '' })
                },
              }, '改场景') : null)
            let body
            if (editingThis) {
              body = h('div', { key: 'edit', style: { display: 'flex', flexDirection: 'column', gap: 4 } },
                h('textarea', {
                  style: styles.field, rows: 3, placeholder: '什么时候用这个 skill，一行一个场景',
                  value: editForm.trigger, onChange: setEditField('trigger'),
                }),
                h('input', {
                  style: styles.field, placeholder: '一句话说明',
                  value: editForm.oneLine, onChange: setEditField('oneLine'),
                }),
                h('input', {
                  style: styles.field, placeholder: '什么时候不要用',
                  value: editForm.notFor, onChange: setEditField('notFor'),
                }),
                h('div', { style: styles.row },
                  h('button', {
                    style: styles.button,
                    disabled: busy || !editForm.trigger.trim() || !editForm.oneLine.trim() || !editForm.notFor.trim(),
                    onClick: saveTrigger,
                  }, busy ? '保存中…' : '保存'),
                  h('button', { style: styles.button, onClick: () => { setEditing(''); setEditMsg('') } }, '取消')))
            } else {
              body = h('div', { style: styles.trigger }, skill.trigger || skill.oneLine || '')
            }
            return h('div', { key: skill.skill, style: styles.card },
              head,
              body,
              skill.missing ? h('div', { style: styles.error }, 'SKILL.md 缺失') : null)
          })
          children.push(h(Section, { key: 'skills', title: '技能（' + visibleSkills.length + '/' + data.skills.length + '）' },
            h('div', { style: styles.row }, sourceChips),
            editMsg ? h('div', { key: 'editMsg', style: editMsg.startsWith('保存失败') ? styles.error : styles.small }, editMsg) : null,
            skillCards))

          const projectCards = data.projects.map((project) => {
            const stale = project.freshness && project.freshness.state === 'stale'
            const freshnessLabel = stale ? 'STALE ' + project.freshness.behindMinutes + ' 分钟' : 'FRESH'
            const parts = [
              h('div', { key: 'head', style: styles.row },
                h('strong', null, project.title || project.slug),
                h('span', { style: Object.assign({}, styles.pill, stale ? styles.pillBad : null) }, freshnessLabel)),
            ]
            if (project.status) parts.push(h('div', { key: 'status', style: styles.small }, project.status))
            if (project.nextSteps && project.nextSteps.length) {
              parts.push(h('ol', { key: 'next', style: styles.list },
                project.nextSteps.map((step, index) => h('li', { key: index }, step))))
            }
            parts.push(h('div', { key: 'files', style: styles.row },
              project.files.map((file) => h('button', {
                key: file.name,
                style: styles.link,
                onClick: () => openFile('memory-bank/' + project.slug + '/' + file.name),
              }, file.name + ' (' + file.lines + ')'))))
            return h('div', { key: project.slug, style: styles.card }, parts)
          })
          if (repoOn) children.push(h(Section, { key: 'projects', title: '项目记忆' }, projectCards))

          // 导入 skill
          const catalogOnly = data.skills.filter((skill) => skill.source === 'catalog' && skill.entry)
          const sourceOptions = [h('option', { key: '__none', value: '' }, '— 从已安装的技能里选 —')]
          for (const skill of catalogOnly) {
            sourceOptions.push(h('option', { key: skill.skill, value: skill.entry }, skill.skill))
          }

          const importParts = [
            h('button', { key: 'toggle', style: styles.button, onClick: () => setImportOpen(!importOpen) },
              importOpen ? '收起导入向导' : '导入 skill'),
          ]
          if (importMsg) importParts.push(h('div', { key: 'msg', style: styles.small }, importMsg))
          if (importOpen) {
            importParts.push(h('select', {
              key: 'pick', style: styles.field, value: '',
              onChange: (event) => {
                const next = Object.assign({}, form)
                next.source = event.target.value
                setForm(next)
                setProbe(null)
              },
            }, sourceOptions))

            importParts.push(h('input', {
              key: 'src', style: styles.field, placeholder: '技能目录或 .md 文件路径',
              value: form.source, onChange: setField('source'),
            }))

            importParts.push(h('div', { key: 'probeRow', style: styles.row },
              h('button', { style: styles.button, disabled: busy || !form.source.trim(), onClick: runProbe },
                busy ? '检查中…' : '检查来源')))

            if (probe) {
              if (probe.ok) {
                importParts.push(h('div', { key: 'probeOk', style: styles.small },
                  '名称 ' + probe.name + ' · ' + probe.files + ' 个文件' +
                  (probe.nameMatches ? '' : ' · frontmatter name 是 ' + probe.frontName) +
                  (probe.willOverwrite ? ' · 仓库里已有同名，会冲突' : '')))
                importParts.push(h('div', { key: 'probeDesc', style: styles.small }, probe.description))
              } else {
                importParts.push(h('div', { key: 'probeErr', style: styles.error }, probe.error || '检查失败'))
              }
            }

            importParts.push(h('textarea', {
              key: 'trigger', style: styles.field, rows: 3,
              placeholder: '什么时候用这个 skill，一行一个场景',
              value: form.trigger, onChange: setField('trigger'),
            }))
            importParts.push(h('input', {
              key: 'one', style: styles.field, placeholder: '一句话说明',
              value: form.oneLine, onChange: setField('oneLine'),
            }))
            importParts.push(h('input', {
              key: 'not', style: styles.field, placeholder: '什么时候不要用',
              value: form.notFor, onChange: setField('notFor'),
            }))
            importParts.push(h('div', { key: 'row2', style: styles.row },
              h('input', { style: styles.field, placeholder: '上游地址（可选）', value: form.upstream, onChange: setField('upstream') }),
              h('input', { style: styles.field, placeholder: '许可证（可选，如 MIT）', value: form.license, onChange: setField('license') })))
            importParts.push(h('label', { key: 'install', style: styles.small },
              h('input', {
                type: 'checkbox', checked: form.install,
                onChange: (event) => {
                  const next = Object.assign({}, form)
                  next.install = event.target.checked
                  setForm(next)
                },
              }),
              ' 同时复制到 ~/.dsh/skills（让 DSH 直接发现）'))
            importParts.push(h('button', {
              key: 'go', style: styles.button,
              disabled: busy || !probe || !probe.ok || !form.trigger.trim() || !form.oneLine.trim() || !form.notFor.trim(),
              onClick: doImport,
            }, busy ? '导入中…' : '确认导入'))
          }
          if (repoOn) children.push(h(Section, { key: 'import', title: '导入 skill' }, importParts))
        } else if (data) {
          children.push(h('div', { key: 'bad', style: styles.error }, data.error || '读取失败'))
        }

        if (state.loading && !data) children.push(h('div', { key: 'loading', style: styles.small }, '正在读取 …'))

        if (preview) {
          children.push(h(Section, { key: 'preview', title: preview.path },
            h('pre', { style: styles.pre }, preview.text)))
        }

        return h('div', { style: styles.root }, children)
      }
    }

    return {
      // 声明注入后按属性访问；用 ctx.get() 在客户端不一定拿得到服务。
      // remote.commands 是复合名，必须单独声明，否则报 "without inject"。
      inject: ['slots', 'sidebarRightTabs', 'sidebarRight', 'remote', 'remote.commands', 'sessions'],
      apply(ctx) {
        const fail = (message, error) => {
          try {
            console.error('[you-may-need-dashboard] ' + message, error)
          } catch (ignore) {
            /* ignore */
          }
        }
        const guard = (label, fn) => {
          try {
            fn()
          } catch (error) {
            fail(label, error)
          }
        }
        const effect = typeof ctx.effect === 'function' ? ctx.effect.bind(ctx) : (fn) => fn()

        const tabs = ctx.sidebarRightTabs
        const right = ctx.sidebarRight

        guard('注册页签类型', () => {
          if (!tabs || typeof tabs.register !== 'function') throw new Error('sidebarRightTabs 不可用')
          effect(() => tabs.register({
            id: TYPE_ID,
            kind: KIND,
            title: () => 'you-may-need',
            guide: [{ id: 'dashboard', title: 'you-may-need' }],
          }))
        })

        const services = { remote: ctx.remote, sessions: ctx.sessions }

        guard('注册面板主体', () => {
          ctx.slots.register(
            { name: 'sidebar.right.pane.tab', key: TYPE_ID, inject: (sessionId) => ({ sessionId }) },
            Dashboard(services),
          )
        })

        // 不依赖右侧栏的入口：输入框旁一个按钮，点开同一页。
        guard('注册输入框按钮', () => {
          function DockButton() {
            return h('button', {
              style: { border: border, background: 'transparent', color: 'inherit', borderRadius: 999, padding: '1px 10px', cursor: 'pointer', font: 'inherit', fontSize: 12 },
              title: '打开 you-may-need 面板',
              onClick: () => {
                try {
                  if (right && typeof right.openTab === 'function') right.openTab(KIND)
                  else fail('sidebarRight.openTab 不可用', '')
                } catch (error) {
                  fail('打开面板失败', error)
                }
              },
            }, 'you-may-need')
          }
          ctx.slots.register({ name: 'conversation.composer.dock', id: TYPE_ID, order: 5 }, DockButton)
        })
      },
    }
  },
})
