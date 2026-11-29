# Liberação de cache por arquivo para Proton Drive

Este projeto adiciona ao rclone uma operação para liberar o espaço ocupado pelo cache de um arquivo **com o Proton Drive montado**. O arquivo permanece visível na pasta, continua na nuvem e pode ser aberto sob demanda. A operação preserva arquivos que estão em uso ou aguardam envio.

**Uso de IA.** Este projeto foi desenvolvido com assistência de IA generativa. O Codex ajudou a escrever o código, os scripts, os testes e esta documentação. O teste de montagem executa o binário compilado em FUSE e verifica o comportamento em arquivos temporários.

Este é um projeto independente. A operação `vfs/evict-file` pertence ao binário modificado, localmente batizado `rclone-protondrive`. A versão de referência testada é a **v1.76.0** do rclone. O patch fica em [patches/vfs-evict-file.patch](patches/vfs-evict-file.patch).

## Requisitos

- Linux com acesso a `/dev/fuse` e `fusermount3`.
- Git, Bash, Python 3 e utilitários Linux como `findmnt` e `mountpoint`.
- Go compatível com o `go.mod` da versão selecionada do rclone. Para a v1.76.0, use Go 1.26 ou superior.
- Para usar com a configuração existente, o comando `protondrive` instalado e o remoto `protondrive:` configurado. Os testes funcionam sem conta Proton.
- Opcionalmente, Dolphin e `kdialog` para o menu de contexto.

## Compilar e instalar

Na raiz deste repositório:

```bash
./scripts/update-rclone.sh v1.76.0 --test-only
./scripts/update-rclone.sh v1.76.0
```

O modo `--test-only` compila e testa em uma montagem temporária. O segundo comando também instala em `~/.local/bin/rclone-protondrive`. Se você precisar usar um Go fora do PATH, defina `GO=/caminho/para/go`. A instalação usa a conta atual, sem sudo. Para testar a instalação em um diretório isolado, defina `RCLONE_PROTONDRIVE_BIN_DIR`.

## Montar e liberar espaço

Na instalação já configurada no CachyOS, monte com `protondrive-mount` e, no Dolphin, use **Proton Drive — Liberar espaço** no menu do arquivo. Se a montagem estiver usando o rclone original, desmonte uma vez antes de iniciar a montagem modificada.

É possível usar o binário diretamente em outro ambiente. O exemplo abre o controle remoto do rclone em um socket Unix dentro de um diretório privativo. Mantenha a permissão `700` do diretório. O controle remoto tem outros comandos além de liberar cache.

```bash
mkdir -p "$HOME/ProtonDrive"
install -d -m 700 "$XDG_RUNTIME_DIR/protondrive"
socket="$XDG_RUNTIME_DIR/protondrive/rc.sock"
~/.local/bin/rclone-protondrive mount protondrive: "$HOME/ProtonDrive" \
  --vfs-cache-mode full --daemon --rc --rc-no-auth --rc-addr "unix://$socket"

~/.local/bin/rclone-protondrive rc --unix-socket "$socket" \
  vfs/evict-file fs=protondrive: "file=Documentos/Exemplo.pdf"
```

O caminho em `file` é relativo à raiz da montagem. Mantenha as aspas para nomes com espaços. O comando retorna os estados abaixo.

| Resposta | Significado |
| --- | --- |
| `removed: true` | O conteúdo em cache foi removido. |
| `busy: true` | O arquivo está em uso, no período de fechamento do rclone ou com alterações pendentes. Feche-o, aguarde alguns segundos e tente de novo. |
| Ambos `false` | Nenhuma entrada com conteúdo disponível para remoção. |

O plugin de checks instalado anteriormente no CachyOS atualiza o ícone ao detectar a mudança nos metadados. Ele é um componente separado do patch neste repositório. Abrir o arquivo novamente, inclusive para gerar uma prévia, pode repovoar o cache.

## Atualizar ou voltar à versão anterior

1. Escolha uma versão estável publicada pelo [rclone](https://github.com/rclone/rclone/releases).
2. Rode `./scripts/update-rclone.sh vX.Y.Z --test-only` para validar a compatibilidade.
3. Rode `./scripts/update-rclone.sh vX.Y.Z` para instalar.
4. Quando terminar as transferências abertas, remonte com `protondrive-mount` para carregar o novo binário.

O script baixa o código do tag escolhido, verifica e aplica o patch, compila e executa o teste FUSE. A instalação só acontece depois que essas etapas passam. A troca do binário é atômica, e a versão anterior fica em `~/.local/bin/rclone-protondrive.previous`. A montagem em execução continua com o processo que já estava rodando. O `rclone` original é atualizado independentemente.

Para restaurar o binário anterior, rode `./scripts/update-rclone.sh --rollback` e remonte quando for conveniente. Só a última versão instalada fica guardada. Se o patch parar de aplicar, a compilação falhar ou um teste falhar, confira a saída e mantenha o binário instalado até adaptar a modificação ao novo código.

## Como a alteração funciona

A operação recebe um caminho relativo e usa o VFS que mantém a montagem. Ela protege o item com os mesmos mutexes do cache, recusa itens em uso ou sujos e remove o conteúdo e os metadados locais. O item em memória é preservado para que uma abertura concorrente continue usando a mesma entrada. A exclusão acontece no cache VFS, sem excluir o arquivo na nuvem ou a entrada na listagem.

O cache VFS pode conter apenas trechos do arquivo. A ação vale tanto para cache parcial quanto completo. Ela libera espaço do cache do rclone. Cópias manuais, miniaturas de outros programas e páginas que o sistema operacional ainda mantém em memória podem continuar disponíveis. A ação não oferece apagamento seguro de dados.

## Testes

O [teste FUSE](tests/mount-cache.sh) monta um diretório local temporário com cache `full` e verifica que:

- Um arquivo aberto e um arquivo aguardando envio são preservados.
- A remoção afeta só a entrada escolhida e mantém o mesmo ID de montagem.
- A leitura seguinte continua funcionando e uma segunda remoção sem cache é aceita.
- Um caminho fora da raiz é rejeitado.

Para testar um binário já compilado, rode `./tests/mount-cache.sh /caminho/para/rclone-protondrive`.

## Licença e origem

O código de referência e a licença são do [projeto rclone](https://github.com/rclone/rclone). O patch é distribuído sob a mesma [licença MIT](LICENSE). Este repositório contém o patch, os scripts e a documentação. Os binários e as configurações da conta Proton ficam na máquina local.
