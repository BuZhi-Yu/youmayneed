/** Read DSH's discovered skill catalog (user roots, custom dirs, built-in providers). */
export async function readCatalog(ctx, agent, signal) {
  let skills
  try {
    skills = ctx.get ? ctx.get('skills') : undefined
  } catch (error) {
    skills = undefined
  }
  if (!skills || typeof skills.list !== 'function') {
    try {
      skills = ctx.skills
    } catch (error) {
      skills = undefined
    }
  }
  if (!skills || typeof skills.list !== 'function') {
    return { items: [], error: 'skills 服务不可用（ctx.get("skills") 与 ctx.skills 都拿不到）' }
  }

  let cwd
  try {
    let wd
    try {
      wd = ctx.get ? ctx.get('workingDirectory') : undefined
    } catch (error) {
      wd = undefined
    }
    if (!wd) {
      try {
        wd = ctx.workingDirectory
      } catch (error) {
        wd = undefined
      }
    }
    if (wd && agent && typeof wd.ensure === 'function') cwd = await wd.ensure(agent, signal)
  } catch (error) {
    /* let the registry use its default */
  }

  try {
    const summaries = await skills.list({ cwd, signal, scope: agent })
    return {
      items: (summaries || []).map((summary) => ({
        name: summary.name,
        description: summary.description || '',
        path: summary.path || '',
        modelInvocable: summary.modelInvocable !== false,
      })),
      error: '',
    }
  } catch (error) {
    return { items: [], error: 'skills.list 失败：' + (error && error.message ? error.message : String(error)) }
  }
}
