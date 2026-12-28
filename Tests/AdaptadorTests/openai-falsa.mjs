// Imita a Responses API da OpenAI e pede, uma a uma, as ferramentas do roteiro. Não usa rede nem limite do plano.
// uso: node openai-falsa.mjs PORTA 'JSON do roteiro' DIARIO
// Cada passo é o JavaScript que o modelo mandaria ao `exec` do Codex.
// Também faz as buscas que o Codex pede. Com "sem lista" na consulta, só devolve o texto. Com "preso", o modelo nunca
// mais responde depois dela.
import fs from 'node:fs'
import http from 'node:http'

const [porta, roteiro, diario] = [Number(process.argv[2]), JSON.parse(process.argv[3]), process.argv[4]]
let volta = 0
let preso = false

http.createServer((pedido, resposta) => {
  let corpo = ''
  pedido.on('data', (parte) => (corpo += parte))
  pedido.on('end', () => {
    if (pedido.url.endsWith('/alpha/search')) {
      fs.appendFileSync(diario, JSON.stringify({ busca: corpo }) + '\n')
      preso = corpo.includes('preso')
      const achado = { type: 'text_result', ref_id: 'turn0search0', url: 'https://swift.org/x', title: 'Swift 7', snippet: 'novidades' }
      resposta.writeHead(200, { 'content-type': 'application/json' })
      return resposta.end(JSON.stringify({ output: 'Swift 7: novidades', ...(corpo.includes('sem lista') ? {} : { results: [achado] }) }))
    }
    if (preso) return
    if (!pedido.url.endsWith('/responses')) {
      resposta.writeHead(404, { 'content-type': 'application/json' })
      return resposta.end('{}')
    }
    const dados = JSON.parse(corpo)
    const devolvidos = dados.input.filter((item) => item.type.endsWith('_output')).map((item) => item.output)
    fs.appendFileSync(diario, JSON.stringify({ modelo: dados.model, esforco: dados.reasoning?.effort, tudo: corpo, devolvidos: JSON.stringify(devolvidos) }) + '\n')
    const passo = roteiro[volta++]
    const id = `resp_${volta}`
    const item = passo
      ? { type: 'custom_tool_call', id: `ct_${volta}`, call_id: `c${volta}`, name: 'exec', input: passo }
      : { type: 'message', role: 'assistant', id: `msg_${volta}`, content: [{ type: 'output_text', text: 'Resumo final.' }] }
    resposta.writeHead(200, { 'content-type': 'text/event-stream' })
    const evento = (e) => resposta.write(`event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`)
    evento({ type: 'response.created', response: { id } })
    evento({ type: 'response.output_item.done', item })
    evento({
      type: 'response.completed',
      response: { id, usage: { input_tokens: 1, input_tokens_details: null, output_tokens: 1, output_tokens_details: null, total_tokens: 2 } },
    })
    resposta.end()
  })
}).listen(porta, '127.0.0.1')
