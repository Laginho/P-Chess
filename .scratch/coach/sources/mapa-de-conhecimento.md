# Mapa de conhecimento: 1000 a 1800 (rapid do Chess.com)

Rascunho 1, 2026-12-30. Serve para o agente achar buracos e pré-requisitos. **Não é um currículo para seguir do começo ao fim.**

**Certeza:** a divisão por faixa é julgamento, baseado em prática comum de treinadores; nenhum estudo encontrado a valida. Rating é ponto de partida para testar, nunca prova de que o aluno sabe.

## Como usar

1. Escolher itens suspeitos pelas partidas, pela aula zero e pela conversa.
2. Testar o item em posições novas, sem aviso do tema.
3. Se falhar, testar também o pré-requisito.
4. Trabalhar primeiro o que aparece mais e custa mais pontos, não o que vem antes na lista.

Cada item fica em um estado: **não testado → não sabe → faz com ajuda → faz sozinho → faz nas partidas**.

## A. Decidir (transversal, vale para todos)

| ID | O aluno consegue | Sinal de que falta | Antes |
|---|---|---|---|
| A1 | Dizer o que o último lance do rival ameaça ou abandona | Perde material para ameaça de um lance; não vê peça solta | - |
| A2 | Conferir xeques, capturas e ameaças antes de jogar | Erros graves com tempo sobrando | A1 |
| A3 | Comparar pelo menos dois lances candidatos | Joga a primeira ideia | A2 |
| A4 | Separar posição crítica de posição simples e dividir o tempo | Rápido no crítico, lento no óbvio, ou sobra muito relógio | A2 |
| A5 | Calcular uma linha com a melhor resposta do rival e avaliar o final | Conta com a resposta que gostaria de receber | A3 |
| A6 | Contar, depois da partida, o que pensou e onde errou | Só repete a avaliação da engine | - |

## B. Tática

| ID | Faixa típica | O aluno consegue | Antes |
|---|---|---|---|
| B1 | 1000-1200 | Contar atacantes e defensores; ver peças soltas | A1 |
| B2 | 1000-1200 | Garfo, cravada, espeto e ataque descoberto em 1 ou 2 lances | B1 |
| B3 | 1000-1200 | Mates básicos em 1 e 2, incluindo última fileira | - |
| B4 | 1200-1500 | Eliminar ou desviar o defensor; sobrecarga | B2 |
| B5 | 1200-1500 | Lance intermediário | A2, B2 |
| B6 | 1200-1500 | Perceber que a tática **não** funciona | A5, B2 |
| B7 | 1500-1800 | Combinar temas; atração, interferência, abertura de linhas | B4, B5 |
| B8 | 1500-1800 | Defender com precisão e achar recurso em posição ruim | A5, B5 |

## C. Estratégia

| ID | Faixa típica | O aluno consegue | Antes |
|---|---|---|---|
| C1 | 1000-1200 | Desenvolver, disputar o centro e proteger o rei | - |
| C2 | 1000-1200 | Trocar peças quando ajuda, sobretudo com vantagem | B1 |
| C3 | 1200-1500 | Achar a pior peça e melhorá-la | C1 |
| C4 | 1200-1500 | Usar coluna aberta, sétima fileira e casa forte | C3 |
| C5 | 1200-1500 | Reconhecer peão isolado, atrasado, dobrado e passado | - |
| C6 | 1500-1800 | Escolher uma ruptura de peão e prepará-la | C4, C5 |
| C7 | 1500-1800 | Atacar o rei com peças suficientes, ou saber que não dá | A5, C3 |
| C8 | 1500-1800 | Limitar o plano do rival antes de seguir o próprio | A1, C6 |

## D. Finais

| ID | Faixa típica | O aluno consegue | Antes |
|---|---|---|---|
| D1 | 1000-1200 | Mate com dama e com torre | - |
| D2 | 1000-1200 | Rei e peão contra rei: oposição, casas-chave, regra do quadrado | - |
| D3 | 1200-1500 | Ativar o rei e criar peão passado | D2, C5 |
| D4 | 1200-1500 | Decidir se a troca para final de peões ganha, empata ou perde | D2, A5 |
| D5 | 1500-1800 | Torres: atividade, Lucena e Philidor | D3 |
| D6 | 1500-1800 | Converter um peão a mais e segurar um peão a menos | D3, D5 |

## E. Abertura

| ID | Faixa típica | O aluno consegue | Antes |
|---|---|---|---|
| E1 | 1000-1200 | Seguir princípios sem decorar linha e evitar armadilhas comuns | C1 |
| E2 | 1200-1500 | Ter um repertório pequeno e explicar onde vão as peças | E1, C3 |
| E3 | 1500-1800 | Ligar cada abertura a ruptura, plano e final típicos | E2, C6 |
| E4 | 1500-1800 | Agir quando o rival sai da linha | E3 |

Para esta faixa, abertura só vira foco se custar pontos nas partidas ou se o aluno travar ao sair dela.

## F. Converter e competir

| ID | O aluno consegue | Antes |
|---|---|---|
| F1 | Vencer posição ganha com segurança, sem procurar brilho | A2, C2 |
| F2 | Administrar o relógio até o fim | A4 |
| F3 | Não deixar uma derrota afetar as partidas seguintes | - |
| F4 | Jogar um bloco de partidas com um único foco | A6 |

## Quando um item avança

Proposta inicial, **aposta a calibrar nos testes**:
1. acerta 4 de 5 posições novas, misturadas e sem aviso. Só conta se o lance for aceitável **e** a explicação estiver certa; numa posição calma, basta dizer que não há golpe. O teste feito na própria aula serve para seguir à próxima, não para avançar o item;
2. repete o resultado pelo menos 7 dias depois;
3. nas partidas seguintes, usa a ideia quando ela aparece. Se não apareceu, fica em "faz sozinho".

## Falta fazer

- Posições de teste e exemplos conferidos para cada item.
- Revisão por um treinador ou jogador forte.
- Testar se agentes diferentes interpretam os itens do mesmo jeito.
