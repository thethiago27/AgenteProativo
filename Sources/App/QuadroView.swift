#if os(macOS)
import Aplicacao
import AppKit
import Dominio
import SwiftUI

/// O Quadro na janela principal: lê apenas o estado já guardado neste Mac, sem consultar Fontes nem o Claude ao abrir (Req 23).
struct QuadroView: View {
    let painel: Painel
    let conversas: Conversas
    @Environment(\.openWindow) private var abrirJanela

    var body: some View {
        let quadro = painel.quadroDoDisco()
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Visão do que está guardado neste Mac. Abrir o Quadro não consulta a internet nem usa o plano do Claude.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(quadro.secoes) { secao in
                    SecaoDoQuadroCard(
                        secao: secao,
                        atualizando: painel.atualizandoSecaoDoQuadro.contains(secao.tipo),
                        planos: secao.tipo == .objetivos ? painel.planosAtivosERecentes : [],
                        atualizar: { painel.atualizarSecaoDoQuadro(secao.tipo) },
                        abrir: { abrirDestino($0) },
                        aprovarEtapa: { planoId, etapaId in painel.aprovarEtapaDoPlano(planoId: planoId, etapaId: etapaId) },
                        retomarEtapa: { planoId, etapaId in painel.retomarEtapaDoPlano(planoId: planoId, etapaId: etapaId) },
                        pausarPlano: { painel.pausarPlano($0) },
                        retomarPlano: { painel.retomarPlano($0) },
                        cancelarPlano: { painel.cancelarPlano($0) }
                    )
                }
            }
            .padding(20)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Quadro")
        .onAppear {
            // Apenas recarrega os dados locais já persistidos em disco, sem rede nem IA (Req 23.3).
            painel.carregarQuadroLocal()
        }
    }

    private func abrirDestino(_ destino: ItemDoQuadro.Destino) {
        switch destino {
        case .assunto(let id):
            conversas.responder(id)
        case .pr(_, _, let urlTexto):
            if let urlTexto, let endereco = try? EnderecoDaWeb(urlTexto) {
                NSWorkspace.shared.open(endereco.url)
            } else {
                painel.aba = .rotinas
                abrirJanela(id: Janela.ajustes)
            }
        case .rotina:
            painel.aba = .rotinas
            abrirJanela(id: Janela.ajustes)
        case .projeto:
            painel.aba = .memoria
            abrirJanela(id: Janela.ajustes)
        case .plano(let id):
            if let assunto = painel.planosAtivosERecentes.first(where: { $0.id == id })?.assuntoId {
                conversas.responder(assunto)
            }
        case .ajustes(let aba):
            painel.aba = aba == "pendencias" ? .pendencias : .geral
            abrirJanela(id: Janela.ajustes)
        }
    }
}

private struct SecaoDoQuadroCard: View {
    let secao: SecaoDoQuadro
    let atualizando: Bool
    let planos: [Plano]
    let atualizar: () -> Void
    let abrir: (ItemDoQuadro.Destino) -> Void
    let aprovarEtapa: (UUID, UUID) -> Void
    let retomarEtapa: (UUID, UUID) -> Void
    let pausarPlano: (UUID) -> Void
    let retomarPlano: (UUID) -> Void
    let cancelarPlano: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(secao.tipo.titulo).font(.title3.bold())
                    HStack(spacing: 8) {
                        Text("Fonte: \(secao.fonte)")
                        if let data = secao.ultimaAtualizacaoValida {
                            Text("· Atualizado \(Rotina.quando(data, agora: .now))")
                        } else {
                            Text("· Sem atualização válida registrada")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                if atualizando {
                    ProgressView().controlSize(.small)
                }
                Button("Atualizar", systemImage: "arrow.clockwise", action: atualizar)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(atualizando)
            }

            if secao.atrasado, let motivo = secao.motivoDoAtraso {
                Label("Atrasado: \(motivo)", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange.opacity(0.12), in: .rect(cornerRadius: 8))
            }

            if secao.itens.isEmpty {
                Text("Nenhum item guardado nesta seção.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                Divider()
                ForEach(secao.itens) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            abrir(item.destino)
                        } label: {
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.titulo).font(.callout.weight(.medium)).foregroundStyle(.primary)
                                    Text(item.detalhe).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(item.situacao)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(.quaternary, in: Capsule())
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if case .plano(let planoId) = item.destino,
                           let plano = planos.first(where: { $0.id == planoId }) {
                            detalhesDoPlano(plano)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(.rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary) }
    }

    @ViewBuilder
    private func detalhesDoPlano(_ plano: Plano) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(plano.etapas, id: \.id) { etapa in
                HStack(alignment: .top, spacing: 8) {
                    Text("• \(etapa.resultadoEsperado) (\(etapa.repositorio.description))")
                        .font(.caption)
                    Spacer()
                    Text(etapa.estado.rawValue)
                        .font(.caption2)
                        .foregroundStyle(etapa.estado == .bloqueada ? .orange : (etapa.estado == .aprovada ? .green : .secondary))
                    if etapa.estado == .bloqueada {
                        Button("Retomar") { retomarEtapa(plano.id, etapa.id) }
                            .controlSize(.mini)
                    }
                    if etapa.criterios.contains(.decisaoHumana), etapa.estado == .aguardandoVerificacao {
                        Button("Aprovar") { aprovarEtapa(plano.id, etapa.id) }
                            .controlSize(.mini)
                            .buttonStyle(.borderedProminent)
                    }
                }
                if let motivo = etapa.motivo, !motivo.isEmpty {
                    Text(motivo).font(.caption2).foregroundStyle(.secondary).padding(.leading, 10)
                }
            }
            if plano.situacao == .ativo || plano.situacao == .pausado {
                HStack(spacing: 8) {
                    if plano.situacao == .ativo {
                        Button("Pausar plano") { pausarPlano(plano.id) }
                    } else {
                        Button("Retomar plano") { retomarPlano(plano.id) }
                    }
                    Button("Cancelar plano", role: .destructive) { cancelarPlano(plano.id) }
                }
                .controlSize(.mini)
                .padding(.top, 2)
            }
        }
        .padding(.leading, 8)
    }
}
#endif
