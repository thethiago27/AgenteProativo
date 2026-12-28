import Foundation

/// De onde veio um endereço que o Claude quer abrir. Só o app sabe: o Claude poderia dizer qualquer coisa.
public enum OrigemDoEndereco: String, Hashable, Sendable {
    /// Está numa mensagem sua.
    case voce
    case busca
    /// Estava numa página já aberta nesta conversa.
    case pagina
    /// Nenhum dos outros: ele montou, ou leu fora da internet.
    case claude
}

/// Um endereço que passou pelas travas em código. Valem antes de qualquer modelo, e de novo a cada redirecionamento.
///
/// Uma página de fora não pode levar o app ao seu roteador nem a um serviço deste Mac. Aqui se vê só o que está escrito:
/// para que IP o nome aponta, quem confere é o leitor, com `redeLocal`.
public struct EnderecoDaWeb: Hashable, Sendable {
    public struct Recusa: Error, Hashable, CustomStringConvertible {
        public let description: String
    }

    /// Um endereço enorme serve mais para levar dados do que para achar uma página.
    public static let maximo = 2_000

    /// Sempre `https`, sem a âncora.
    public let url: URL
    public let host: String

    /// Aceita sem o começo, como em `swift.org/blog`.
    public init(_ texto: String) throws(Recusa) {
        let texto = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard texto.count <= Self.maximo else { throw Recusa(description: "Endereço com mais de \(Self.maximo) caracteres.") }
        guard var partes = URLComponents(string: texto.contains("://") ? texto : "https://" + texto), let host = partes.encodedHost, !host.isEmpty else {
            throw Recusa(description: "Não entendi o endereço.")
        }
        guard let esquema = partes.scheme?.lowercased(), ["http", "https"].contains(esquema) else {
            throw Recusa(description: "Só abro endereços http e https.")
        }
        guard partes.user == nil, partes.password == nil else { throw Recusa(description: "O endereço leva usuário ou senha.") }
        let nome = Self.nome(host)
        guard !nome.isEmpty, !nome.contains("%") else { throw Recusa(description: "Não entendi o endereço.") }
        guard !Self.local(nome) else { throw Recusa(description: "\(nome) fica na rede local ou neste Mac. Só abro páginas da internet.") }
        // O macOS barra o `http` num app, e pela rede ele poderia chegar trocado.
        if esquema == "http" {
            partes.scheme = "https"
            if partes.port == 80 { partes.port = nil }
        }
        partes.fragment = nil
        guard let url = partes.url else { throw Recusa(description: "Não entendi o endereço.") }
        self.url = url
        self.host = nome
    }

    private static func nome(_ host: String) -> String {
        var nome = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        while nome.hasSuffix(".") { nome.removeLast() }
        return nome
    }

    // MARK: Rede local

    /// Nomes que só existem dentro de casa ou da empresa.
    private static let finaisLocais: Set<String> = ["localhost", "local", "internal", "intranet", "lan", "home", "corp", "arpa"]

    private static func local(_ nome: String) -> Bool {
        if nome.contains(":") || ipv4(nome) != nil { return redeLocal(nome) }
        // Sem ponto, como `roteador`, o nome é da rede em que o Mac está.
        guard nome.contains("."), let fim = nome.split(separator: ".").last else { return true }
        return finaisLocais.contains(String(fim))
    }

    /// Este IP não é da internet: é deste Mac, da rede local, reservado ou não dá para entender.
    public static func redeLocal(_ ip: String) -> Bool {
        if let numero = ipv4(ip) { return reservado(numero) }
        // O que vem depois do `%` é só a placa de rede.
        var bytes = [UInt8](repeating: 0, count: 16)
        guard inet_pton(AF_INET6, String(ip.prefix { $0 != "%" }), &bytes) == 1 else { return true }
        let final = bytes[12...].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        // Um IPv4 escrito dentro de um IPv6: `::ffff:10.0.0.1`, e o NAT64 `64:ff9b::`.
        if bytes[..<10].allSatisfy({ $0 == 0 }), bytes[10] == 0xFF, bytes[11] == 0xFF { return reservado(final) }
        if Array(bytes[..<12]) == [0, 0x64, 0xFF, 0x9B, 0, 0, 0, 0, 0, 0, 0, 0] { return reservado(final) }
        // Só 2000::/3 é da internet: fora dela ficam `::1`, fc00::/7, fe80::/10 e ff00::/8.
        return bytes[0] & 0xE0 != 0x20
    }

    /// Lê também `127.1`, `0x7f000001` e `2130706433`, que o sistema entende como 127.0.0.1.
    private static func ipv4(_ texto: String) -> UInt32? {
        var endereco = in_addr()
        return inet_aton(texto, &endereco) == 0 ? nil : UInt32(bigEndian: endereco.s_addr)
    }

    private static func reservado(_ ip: UInt32) -> Bool {
        func dentro(_ base: UInt32, _ bits: UInt32) -> Bool { ip >> (32 - bits) == base >> (32 - bits) }
        return dentro(0x0000_0000, 8) || dentro(0x0A00_0000, 8) // 0.0.0.0/8 e 10.0.0.0/8
            || dentro(0x6440_0000, 10) || dentro(0x7F00_0000, 8) // 100.64.0.0/10 e 127.0.0.0/8
            || dentro(0xA9FE_0000, 16) || dentro(0xAC10_0000, 12) // 169.254.0.0/16 e 172.16.0.0/12
            || dentro(0xC000_0000, 24) || dentro(0xC0A8_0000, 16) // 192.0.0.0/24 e 192.168.0.0/16
            || ip >= 0xE000_0000 // Multicast e reservados
    }

    // MARK: Comparar e achar

    /// O mesmo para `http://www.Swift.org/blog/` e `swift.org/blog`: serve para reconhecer um endereço já visto.
    public var chave: String {
        let nome = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        var caminho = url.path(percentEncoded: false)
        while caminho.hasSuffix("/") { caminho.removeLast() }
        let porta = url.port.flatMap { $0 == 443 ? nil : ":\($0)" } ?? ""
        return nome + porta + caminho + (url.query(percentEncoded: false).map { "?\($0)" } ?? "")
    }

    /// Leva mais do que o nome do site.
    public var completo: Bool { !["", "/"].contains(url.path()) || url.query() != nil }

    /// O nome antes do `@` de um e-mail não conta. Os nomes aceitam acento.
    private static let expressao = try! NSRegularExpression(
        pattern: #"(?<![@\w.-])(?:https?://)?(?:[\p{L}\p{N}-]+\.)+\p{L}{2,}(?::\d+)?(?:[/?][^\s<>"'\[\]]*)?"#, options: .caseInsensitive
    )

    /// Os endereços escritos num texto, na ordem, menos os que as travas recusam.
    public static func achar(em texto: String) -> [EnderecoDaWeb] {
        expressao.matches(in: texto, range: NSRange(texto.startIndex..., in: texto)).compactMap { achado in
            guard let trecho = Range(achado.range, in: texto) else { return nil }
            var endereco = String(texto[trecho])
            // A pontuação é da frase, e o parêntese sem par é do link em Markdown.
            while let ultima = endereco.last, ".,;:!?*_`".contains(ultima) || (ultima == ")" && !endereco.contains("(")) { endereco.removeLast() }
            return try? EnderecoDaWeb(endereco)
        }
    }
}
