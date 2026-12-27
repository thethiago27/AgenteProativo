// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AgenteProativo",
    platforms: [.macOS(.v26)],
    targets: [
        // Regras puras. Não conhece GitHub, Claude nem macOS.
        .target(name: "Dominio"),
        // Casos de uso e portas (protocolos).
        .target(name: "Aplicacao", dependencies: ["Dominio"]),
        // Adaptadores: ACP, GitHub, git, disco, Keychain.
        .target(name: "Infra", dependencies: ["Dominio", "Aplicacao"]),
        // Triagem no aparelho com Foundation Models.
        .target(name: "TriagemApple", dependencies: ["Dominio", "Aplicacao"]),
        // App de barra de menu.
        .executableTarget(name: "AgenteProativo", dependencies: ["Aplicacao", "Infra", "TriagemApple"], path: "Sources/App"),
        // Confere login, modo de permissão, uso do plano e GitHub, sem gastar limite.
        .executableTarget(name: "diagnostico", dependencies: ["Infra", "TriagemApple"], path: "Sources/Diagnostico"),
        .testTarget(name: "NucleoTests", dependencies: ["Dominio", "Aplicacao"]),
        .testTarget(name: "AdaptadorTests", dependencies: ["Infra"], exclude: ["servidor-falso.mjs"]),
    ]
)
