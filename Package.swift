// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AgenteProativo",
    platforms: [.macOS(.v26)],
    dependencies: [
        // Só o tokenizador do modelo de busca. Versão fixa: mudar os tokens muda os vetores.
        .package(url: "https://github.com/huggingface/swift-transformers", exact: "1.4.0"),
    ],
    targets: [
        // Regras puras. Não conhece GitHub, Claude nem macOS.
        .target(name: "Dominio"),
        // Casos de uso e portas (protocolos).
        .target(name: "Aplicacao", dependencies: ["Dominio"]),
        // Adaptadores: ACP, GitHub, git, disco, Keychain.
        .target(name: "Infra", dependencies: [
            "Dominio", "Aplicacao",
            .product(name: "Tokenizers", package: "swift-transformers", condition: .when(platforms: [.macOS])),
        ]),
        // Triagem no aparelho com Foundation Models.
        .target(name: "TriagemApple", dependencies: ["Dominio", "Aplicacao"]),
        // App de barra de menu.
        .executableTarget(name: "AgenteProativo", dependencies: ["Aplicacao", "Infra", "TriagemApple"], path: "Sources/App"),
        // Indexa e busca o seu conhecimento local pela linha de comando.
        .executableTarget(name: "memoria", dependencies: ["Dominio", "Aplicacao", "Infra"], path: "Sources/Memoria"),
        // Confere login, modo de permissão, uso do plano e GitHub, sem gastar limite.
        // Os casos do `diagnostico revisor` são lidos da pasta do código, ao lado dele.
        .executableTarget(name: "diagnostico", dependencies: ["Infra", "TriagemApple"], path: "Sources/Diagnostico", exclude: ["casos-do-revisor.json"]),
        // Segue e consulta a Trilha do app pelo Terminal.
        .executableTarget(name: "trilha", dependencies: ["Dominio", "Infra"], path: "Sources/Trilha"),
        .testTarget(name: "NucleoTests", dependencies: ["Dominio", "Aplicacao"]),
        .testTarget(name: "AdaptadorTests", dependencies: ["Dominio", "Aplicacao", "Infra"], exclude: ["servidor-falso.mjs", "openai-falsa.mjs"]),
    ]
)
