import { assert, test } from 'orca/testing'
import { connect } from './worker.mjs'
test('forwards no session data and opens the native menu on demand', async () => {
  const handlers: Record<string, Function> = {}
  const calls:string[] = []
  function register(name:string, f:Function){ handlers[name]=f }
  connect({events:{on:register},commands:{register}}, (...args:string[])=>calls.push(...args), ()=>calls.push('launch'))
  await handlers['agent.status.changed']({state:'waiting',title:'private'})
  await handlers['pet.open']()
  assert.deepEqual(calls,['refresh','launch','menu'])
})
