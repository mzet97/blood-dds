# STATUS

Estado do BloodDDS em 2026-12-29 (horário de Brasília). Este arquivo é o primeiro a ser lido ao
retomar: ele diz o que está verificado, o que mudou, o que falhou de forma reproduzível, o que
falta testar e qual é o próximo comando útil.

## Último marco verificado

**M0 — Ambiente reproduzível e esqueletos dos cinco pacotes.** Portão de comando completo
executado nos cinco pacotes: `blood check` ok, `blood lint` 0 achados, `blood test` ok em
dev, `--engine native` e `--release`, `blood build` de todas as entradas com execução, e
`readelf -d` listando apenas `libc.so.6`. Auditoria AUDIT-01 sem nenhum padrão proibido.
Critério de avanço atendido: biblioteca importada por um consumidor mínimo, testes descobertos
e capacidades de plataforma registradas em `docs/environment.md`.

## O que foi implementado

- Ambiente WSL2 Ubuntu 24.04.4 (x86-64-v3, rede em modo espelhado) com Clang 18.1.3, `lld` e
  `tshark` instalados; Blood 0.0.26 Linux instalado em escopo do usuário com sha256 conferido
  (`~/.local/opt/blood-0.0.26`). Cada saída observada está em `docs/environment.md`.
- Cinco repositórios em `D:\TI\git` (branch `main`, MIT): `blood-cdr`, `blood-rtps`,
  `blood-udp`, `blood-idl` e `BloodDDS` (repositório `blood-dds`), todos com a biblioteca na
  raiz (`package.blood`), `workspace.blood` com `toolchain: "0.0.26"` e membro `examples`.
- `blood_dds` depende de `blood_cdr`, `blood_rtps` e `blood_udp` por `.Git { url: "file://…" }`
  com `package.lock` fixando os commits; o exemplo do BloodDDS imprime uma linha de cada pacote.
- Cinco probes compilados em `blood-udp/examples/probes` (bytes/inteiros/md5, relógio, UDP
  loopback com truncamento, nonblocking + `Poll` com timeout, multicast e compartilhamento de
  porta), todos executados e registrados.
- Documentos: `README.md`, `docs/environment.md`, `docs/architecture.md`,
  `docs/conformance.md` (ENV-01…16, AUDIT-01/02 PASS; linhas de M1 em NOT RUN),
  `docs/interop.md` (NOT RUN).

## Alterações locais (não publicadas)

Nada foi publicado ainda. Nenhum repositório foi criado no GitHub; nenhuma tag foi feita; nada
foi submetido em blood.so. As publicações começam quando `blood_cdr`, `blood_udp` e `blood_rtps`
tiverem conteúdo real (M1).

## Falhas reproduzíveis

Nenhuma no estado atual. Durante o M0, três comportamentos da plataforma foram descobertos e
estão documentados em `docs/environment.md` (datagrama acima de `max` é descartado pelo
`recv_from`; entrega no loopback não é síncrona com `send_to`; sem `SO_REUSEADDR` em `bind_udp`).
`blood test --seeds 0:64` recusa (`refused=1`) enquanto não houver teste com parâmetro `(seed)`;
não é falha, é ausência de testes semeados até o M1.

## Testes restantes

Nenhum bloqueia o avanço do M0. A partir do M1, cada linha de `docs/conformance.md` vira teste.

## Pendências conhecidas

- Multicast entre hosts no WSL2 (modo espelhado): não verificado; vai para o teste de duas
  máquinas do M6. Para o laboratório local, a descoberta SPDP terá modo unicast (peers) se o
  multicast entre WSL e Windows não funcionar.
- Commit `e3d368df1b1f` do `cyclonedds-rust` não existe localmente: precisa de rede para o clone
  em M2.
- Segundo host (servidor): o dono informa IP e SO quando o M6 começar.

## Próximo comando útil

Começar o M1 por `blood_cdr` com o teste que falha — vetor XCDR1 de 20 bytes em little-endian
(`docs/conformance.md`, CDR-01) — em `cd /mnt/d/TI/git/blood-cdr && blood test`.
