#if os(macOS)
import AppKit
import Dominio
import Infra
import SwiftUI

/// Tudo o que o app usa de fora, numa tela só: as contas, as chaves, os repositórios, os e-mails e a agenda.
struct ConexoesView: View {
    let painel: Painel
    @State private var escolhendo = false
    @State private var saindo: ContaDoGmail?
    @State private var apagando: Conexoes.Servico?

    private var conexoes: Conexoes { painel.conexoes }

    var body: some View {
        Form {
            if let aviso = painel.preparo ?? (painel.religando ? "A mudança vale assim que o trabalho em andamento acabar." : nil) {
                Section { HStack { ProgressView().controlSize(.small); Text(aviso) } }
            }
            Section("Assistente") { assistente }
            Section("Claude") { claude }
            Section("ChatGPT") { chatgpt }
            Section("Gemini") { gemini }
            Section("GitHub") { github }
            Section("Gmail") { gmail }
            Section("Calendário") { calendario }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $escolhendo, allowedContentTypes: [.json]) { painel.conectarGmail($0) }
        .fileDialogDefaultDirectory(.downloadsDirectory)
        .confirmationDialog("Desconectar \(saindo?.id ?? "")?", isPresented: Binding { saindo != nil } set: { if !$0 { saindo = nil } }, presenting: saindo) { conta in
            Button("Desconectar e apagar", role: .destructive) { painel.desconectarGmail(conta) }
        } message: { _ in
            Text("Os e-mails desta conta saem do índice deste Mac e o acesso é devolvido ao Google. Nada muda no seu Gmail.")
        }
        .confirmationDialog(
            apagando == .github ? "Apagar o token do GitHub?" : "Apagar a chave do Gemini?",
            isPresented: Binding { apagando != nil } set: { if !$0 { apagando = nil } }, presenting: apagando
        ) { servico in
            Button("Apagar", role: .destructive) { if servico == .github { conexoes.apagarGitHub() } else { conexoes.apagarGemini() } }
        } message: { servico in
            Text(servico == .github
                ? "O agente para de cuidar dos repositórios até você colar outro. No GitHub, o token continua valendo até você o apagar lá."
                : "O app volta a perguntar antes de cada mudança nova e de cada página. No Google, a chave continua valendo até você a apagar lá.")
        }
        // De novo quando o app acaba de se preparar: antes disso não dá para falar com o Claude nem com o ChatGPT.
        .task(id: conexoes.configuracao == nil) { conexoes.conferir() }
        // Você pode ter mudado a permissão nos Ajustes do Sistema com a janela aberta.
        .onAppear { painel.conferirCalendario() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            painel.conferirCalendario()
        }
    }

    // MARK: Assistente e Claude

    @ViewBuilder private var assistente: some View {
        Toggle("Deixar o assistente usar o Mac e a internet", isOn: Binding(get: { conexoes.assistente }, set: { conexoes.ligarAssistente($0) }))
        explicacao("""
            Ele lê arquivos sem perguntar, menos senhas, navegadores, mensagens e outras pastas protegidas. O que muda algo passa pelo \
            revisor ou por você. Desligado, a conversa só consulta a memória, os e-mails e a agenda.
            """)
        if let erro = conexoes.erroAoGuardar { alerta(erro) }
    }

    @ViewBuilder private var claude: some View {
        LabeledContent("Claude Code") {
            if naoPreparou || naoDeu(.claude) {
                Button("Tentar de novo") { painel.religar(); conexoes.conferir() }
            }
            if naoPreparou { Text("Não ligou").foregroundStyle(.orange) } else { situacao(.claude) }
        }
        explicacao("É quem responde nas conversas e faz as tarefas, com a sua assinatura. O app usa a conta em que o Claude Code já entrou.")
        if naoPreparou, let erro = painel.erro { alerta(erro) }
    }

    // MARK: ChatGPT

    @ViewBuilder private var chatgpt: some View {
        LabeledContent("Pesquisa na internet") {
            if conexoes.ocupados.contains(.chatgpt) {
                ProgressView().controlSize(.small)
                Button("Cancelar") { conexoes.cancelarLogin() }
            } else {
                // Sem o app pronto, ninguém está conferindo: a roda giraria para sempre.
                if naoPreparou { Text("Não conferido").foregroundStyle(.secondary) } else { situacao(.chatgpt) }
                if conexoes.situacao(.chatgpt).ligada {
                    Button("Sair") { conexoes.sairDoChatGPT() }
                } else {
                    Button("Entrar…") { conexoes.entrarNoChatGPT() }.buttonStyle(.borderedProminent).disabled(conexoes.configuracao == nil)
                }
            }
        }
        explicacao(conexoes.ocupados.contains(.chatgpt)
            ? "Entre na sua conta no navegador que abriu."
            : "Usa a sua assinatura do ChatGPT. Sem ela, o assistente ainda abre as páginas que você indicar.")
        if let falha = conexoes.falhas[.chatgpt] { alerta(falha) }
    }

    // MARK: Gemini

    @ViewBuilder private var gemini: some View {
        LabeledContent("Revisor") { situacao(.gemini) }
        explicacao("""
            Um segundo olhar antes de o assistente mudar algo ou abrir uma página. O que ele acha seguro passa sem perguntar a você. \
            Sem a chave, toda mudança nova e toda página perguntam.
            """)
        CampoDeChave(
            nome: "Chave do Gemini", criar: ChaveDoGemini.criar, tem: conexoes.situacao(.gemini).ligada, ocupado: conexoes.ocupados.contains(.gemini),
            guardar: conexoes.guardarGemini
        ) { apagando = .gemini }
        explicacao("Use um projeto com cobrança ativa: no nível gratuito, o Google pode usar o que recebe para melhorar os produtos dele.")
        if let falha = conexoes.falhas[.gemini] { alerta(falha) }
    }

    // MARK: GitHub

    @ViewBuilder private var github: some View {
        LabeledContent("Agente de repositórios") { situacao(.github) }
        explicacao("""
            Ele corrige o que quebra nos repositórios que você marcar e abre um PR em rascunho. O link abre o GitHub com as permissões \
            certas: falta escolher os repositórios e gerar o token.
            """)
        CampoDeChave(
            nome: "Token do GitHub", criar: ClienteGitHub.criarToken, tem: CofreDeToken.tem(.github), ocupado: conexoes.ocupados.contains(.github),
            guardar: conexoes.guardarGitHub
        ) { apagando = .github }
        if let falha = conexoes.falhas[.github] { alerta(falha) }
        if !conexoes.repositorios.isEmpty || !conexoes.escolhidos.isEmpty { ListaDeRepositorios(conexoes: conexoes) }
        Toggle("Dividir as tarefas com subagentes", isOn: Binding(get: { conexoes.subagentes }, set: { conexoes.ligarSubagentes($0) }))
        if conexoes.subagentes {
            Toggle("Incluir os modelos do GPT", isOn: Binding(get: { conexoes.gptNosSubagentes }, set: { conexoes.incluirGPT($0) }))
            explicacao("O código que eles lerem vai para a OpenAI. Precisa do login do ChatGPT e gasta a cota dele.")
        } else {
            explicacao("Outros modelos fazem partes de cada tarefa, e o Gemini escolhe qual. Gasta mais do seu plano.")
        }
    }

    // MARK: E-mail e agenda

    @ViewBuilder private var calendario: some View {
        switch painel.calendario {
        case .naoPerguntado:
            LabeledContent("Agenda do Mac") {
                Button("Permitir calendário") { painel.permitirCalendario() }.buttonStyle(.borderedProminent)
            }
            explicacao("Entram 12 meses para trás e 12 para a frente, de todas as contas do app Calendário. Feriados e aniversários ficam de fora.")
        case .liberado:
            LabeledContent("Agenda do Mac") {
                Text(painel.diasDeAgenda.map { "\($0) dias com compromisso" } ?? "Ligada").foregroundStyle(.secondary)
            }
            HStack {
                explicacao("Fica só no seu Mac e nunca chega ao agente. Para desligar e apagar, tire a permissão nos Ajustes.")
                Spacer()
                abrirAjustes
            }
        case .negado:
            LabeledContent("Agenda do Mac") { Text("Desligada").foregroundStyle(.secondary) }
            HStack {
                explicacao("O macOS não pergunta duas vezes. Para ligar, permita Acesso Total em Calendários.")
                Spacer()
                abrirAjustes
            }
        }
        if let erro = painel.erroDasFontes {
            Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
        }
    }

    @ViewBuilder private var gmail: some View {
        ForEach(painel.contas) { conta in
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent(conta.id) {
                    HStack {
                        if conta.erro != nil { Button("Conectar de novo") { painel.reconectarGmail(conta) }.disabled(painel.conectando) }
                        Button("Desconectar", role: .destructive) { saindo = conta }.disabled(painel.desconectando)
                    }
                }
                if let erro = conta.erro {
                    Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.caption).textSelection(.enabled)
                } else if let total = conta.total, conta.indexadas < total {
                    ProgressView(value: Double(conta.indexadas), total: Double(total)) {
                        explicacao("\(conta.indexadas) de \(total) conversas. A primeira carga vai aos poucos, com o app aberto.")
                    }
                } else {
                    explicacao(conta.total.map { "\($0) conversas" } ?? "Listando as conversas…")
                }
            }
        }
        HStack {
            explicacao("Entram os e-mails da semana anterior à conexão e todos os que chegarem depois, só para leitura, sem promoções, redes sociais, fóruns, spam e lixeira. Fica no seu Mac e nunca chega ao agente.")
            Spacer()
            if painel.conectando {
                ProgressView().controlSize(.small)
                Button("Cancelar") { painel.cancelarLogin() }
            }
        }
        if painel.conectando {
            explicacao("Entre na conta e dê a permissão no navegador que abriu.")
        } else {
            passo(1, "Entre no Google com a conta que vai conectar e crie um projeto do tipo App para computador. Marque a opção de usar com um agente de IA: sem ela, o Gmail recusa os pedidos.") {
                Link("Abrir o Google Cloud", destination: ContasGmail.criarCliente)
            }
            passo(2, "Baixe o JSON antes de fechar aquela janela, porque a chave não aparece de novo. Escolha o arquivo aqui e aprove no navegador. Depois, pode apagá-lo.") {
                Button("Escolher o JSON…") { escolhendo = true }
            }
        }
        if let erro = painel.erroDoGmail {
            Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
        }
    }

    // MARK: Peças

    /// Faltou o Node, a internet para instalar o conector, ou o config.json tem um erro.
    private var naoPreparou: Bool { conexoes.configuracao == nil && painel.preparo == nil && painel.erro != nil }

    private func naoDeu(_ servico: Conexoes.Servico) -> Bool { if case .erro = conexoes.situacao(servico) { true } else { false } }

    @ViewBuilder private func situacao(_ servico: Conexoes.Servico) -> some View {
        switch conexoes.situacao(servico) {
        case .conferindo: ProgressView().controlSize(.small)
        case .ligado(let quem): Label(quem, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .desligado: Text("Desligado").foregroundStyle(.secondary)
        case .erro(let motivo): Label(motivo, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
        }
    }

    private func passo(_ numero: Int, _ texto: String, @ViewBuilder controle: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("\(numero).").foregroundStyle(.secondary)
            explicacao(texto)
            Spacer()
            controle()
        }
    }

    private func alerta(_ texto: String) -> some View {
        Label(texto, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
    }

    private var abrirAjustes: some View {
        Button("Abrir Ajustes") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
        }
    }

    private func explicacao(_ texto: String) -> some View {
        Text(texto).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Uma chave para colar. Só aparece aqui enquanto você a digita: depois de guardada, fica no Keychain.
private struct CampoDeChave: View {
    let nome: String
    let criar: URL
    let tem: Bool
    let ocupado: Bool
    let guardar: (String) async -> Bool
    let apagar: () -> Void
    @State private var chave = ""
    @State private var trocando = false

    var body: some View {
        if tem, !trocando {
            HStack {
                Spacer()
                if ocupado { ProgressView().controlSize(.small) }
                Button("Trocar…") { trocando = true }
                Button("Apagar…", role: .destructive, action: apagar)
            }
            .disabled(ocupado)
        } else {
            HStack {
                SecureField(nome, text: $chave, prompt: Text("Cole aqui")).onSubmit(salvar)
                if ocupado { ProgressView().controlSize(.small) }
                Button("Salvar", action: salvar).disabled(chave.allSatisfy(\.isWhitespace) || ocupado)
                if trocando { Button("Cancelar") { limpar() } }
                Link("Criar", destination: criar)
            }
        }
    }

    private func salvar() { Task { if await guardar(chave) { limpar() } } }

    private func limpar() {
        chave = ""
        trocando = false
    }
}

/// Os repositórios em que você grava, para marcar. Os marcados ficam em cima.
private struct ListaDeRepositorios: View {
    let conexoes: Conexoes
    @State private var procura = ""

    /// Um escolhido que o token não alcança também aparece, para dar para desmarcar.
    private var linhas: [Repositorio] {
        let outros = conexoes.repositorios.map(\.id).filter { !conexoes.escolhidos.contains($0) }
        return (conexoes.escolhidos + outros).filter { procura.isEmpty || $0.description.localizedCaseInsensitiveContains(procura) }
    }

    var body: some View {
        if conexoes.repositorios.count > 8 { TextField("Procurar repositório", text: $procura, prompt: Text("Procurar repositório")).labelsHidden() }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) { ForEach(linhas, id: \.self, content: linha) }.padding(.vertical, 2)
        }
        .frame(height: min(220, CGFloat(max(1, linhas.count)) * 28))
    }

    private func linha(_ repositorio: Repositorio) -> some View {
        Toggle(isOn: Binding(get: { conexoes.escolhidos.contains(repositorio) }, set: { _ in conexoes.alternar(repositorio) })) {
            HStack {
                Text(repositorio.description)
                if conexoes.repositorios.first(where: { $0.id == repositorio })?.privado == true {
                    Image(systemName: "lock").foregroundStyle(.secondary).help("Privado")
                }
                Spacer()
                if let faltando = conexoes.semAcesso[repositorio], !faltando.isEmpty {
                    Text("Sem acesso a \(faltando.joined(separator: ", "))").font(.caption).foregroundStyle(.orange)
                        .help("O token não tem essa permissão, ou o recurso está desligado no repositório.")
                }
            }
        }
        .toggleStyle(.checkbox)
    }
}
#endif
