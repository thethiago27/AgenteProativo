// Imita a API do modelo e pede, uma a uma, as ferramentas do roteiro. Não usa rede nem limite do plano.
// uso: node servidor-falso.mjs PORTA 'JSON do roteiro'
import http from 'node:http'

const [porta, roteiro] = [Number(process.argv[2]), JSON.parse(process.argv[3])]
let volta = 0

http.createServer((pedido, resposta) => {
  let corpo = ''
  pedido.on('data', (parte) => (corpo += parte))
  pedido.on('end', () => {
    if (!pedido.url.startsWith('/v1/messages') || pedido.url.includes('count_tokens')) {
      resposta.writeHead(200, { 'content-type': 'application/json' })
      return resposta.end('{"input_tokens":1}')
    }
    const dados = JSON.parse(corpo)
    const principal = (dados.tools ?? []).some((ferramenta) => ferramenta.name === 'Bash')
    const passo = principal ? roteiro[volta++] : undefined
    const bloco = passo
      ? { type: 'tool_use', id: `toolu_${volta}`, name: passo[0], input: passo[1] }
      : { type: 'text', text: 'Resumo final.' }
    const mensagem = {
      id: `msg_${volta}`, type: 'message', role: 'assistant', model: dados.model, content: [],
      stop_reason: null, stop_sequence: null, usage: { input_tokens: 1, output_tokens: 1 },
    }
    const fim = passo ? 'tool_use' : 'end_turn'
    if (!dados.stream) {
      resposta.writeHead(200, { 'content-type': 'application/json' })
      return resposta.end(JSON.stringify({ ...mensagem, content: [bloco], stop_reason: fim }))
    }
    resposta.writeHead(200, { 'content-type': 'text/event-stream' })
    const evento = (type, campos) => resposta.write(`event: ${type}\ndata: ${JSON.stringify({ type, ...campos })}\n\n`)
    evento('message_start', { message: mensagem })
    evento('content_block_start', { index: 0, content_block: passo ? { ...bloco, input: {} } : { type: 'text', text: '' } })
    evento('content_block_delta', {
      index: 0,
      delta: passo ? { type: 'input_json_delta', partial_json: JSON.stringify(passo[1]) } : { type: 'text_delta', text: bloco.text },
    })
    evento('content_block_stop', { index: 0 })
    evento('message_delta', { delta: { stop_reason: fim, stop_sequence: null }, usage: { output_tokens: 1 } })
    evento('message_stop', {})
    resposta.end()
  })
}).listen(porta, '127.0.0.1')
