#!/usr/bin/env bash
# ==================================================
# gerar-chave-ssh-gitlab.sh
#
# Para que serve:
#   Gerar um par de chaves SSH e cadastrar automaticamente
#   a chave pública na conta do GitLab.
#
# O que faz:
#   1. Solicita um Personal Access Token do GitLab.
#   2. Solicita um nome para identificar a chave.
#   3. Gera um par de chaves Ed25519.
#   4. Cadastra a chave pública na conta via API.
#   5. Salva as chaves em ~/.ssh.
#   6. Exibe a chave pública e o caminho da privada.
#
# Segurança:
#   - Chave privada sem passphrase (necessário para ArgoCD).
#   - Permissão 600 na chave privada.
#   - Permissão 644 na chave pública.
#   - Token solicitado sem exibição no terminal.
#   - Arquivo temporário do token removido ao finalizar.
#   - Não sobrescreve chaves existentes.
#
# Pré-requisitos:
#   - ssh-keygen
#   - curl
#   - jq
# ==================================================

set -Eeuo pipefail

# ==================================================
# Configuração
# ==================================================

GITLAB_API="https://gitlab.com/api/v4/user/keys"
SSH_DIR="$HOME/.ssh"

# ==================================================
# Validações
# ==================================================

for cmd in ssh-keygen curl jq; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Erro: comando '$cmd' não encontrado."
        exit 1
    fi
done

# ==================================================
# Identificação da chave
# ==================================================

echo
echo "=========================================="
echo "       GERADOR DE CHAVE SSH - GITLAB"
echo "=========================================="
echo

read -r -p "Nome da chave [argocd-gitlab]: " KEY_NAME
KEY_NAME="${KEY_NAME:-argocd-gitlab}"

if [[ ! "$KEY_NAME" =~ ^[a-zA-Z0-9_-]+$ ]]; then
    echo "Erro: utilize apenas letras, números, hífen e underscore."
    exit 1
fi

KEY_TITLE="$KEY_NAME"

PRIVATE_KEY="$SSH_DIR/$KEY_NAME"
PUBLIC_KEY="$PRIVATE_KEY.pub"

# ==================================================
# Preparação
# ==================================================

mkdir -p "$SSH_DIR"
chmod 700 "$SSH_DIR"

if [[ -e "$PRIVATE_KEY" || -e "$PUBLIC_KEY" ]]; then
    echo "Erro: já existem arquivos com esse nome:"
    echo "$PRIVATE_KEY"
    echo "$PUBLIC_KEY"
    exit 1
fi

TMP_DIR="$(mktemp -d)"
chmod 700 "$TMP_DIR"

cleanup() {
    rm -rf "$TMP_DIR"
    unset GITLAB_TOKEN 2>/dev/null || true
}

trap cleanup EXIT

API_CONFIG="$TMP_DIR/curl.conf"
API_RESPONSE="$TMP_DIR/response.json"

# ==================================================
# Token GitLab
# ==================================================

echo
echo "Informe um Personal Access Token do GitLab."
echo "O token precisa possuir o escopo: api"
echo

read -r -s -p "GitLab Personal Access Token: " GITLAB_TOKEN
printf '\n'

if [[ -z "$GITLAB_TOKEN" ]]; then
    echo "Erro: token não informado."
    exit 1
fi

# Armazena o header em arquivo temporário protegido.
printf 'header = "PRIVATE-TOKEN: %s"\n' "$GITLAB_TOKEN" > "$API_CONFIG"
chmod 600 "$API_CONFIG"

unset GITLAB_TOKEN

# ==================================================
# Geração das chaves
# ==================================================

echo
echo "Gerando par de chaves SSH..."

ssh-keygen \
    -t ed25519 \
    -C "$KEY_TITLE" \
    -f "$PRIVATE_KEY" \
    -N ""

chmod 600 "$PRIVATE_KEY"
chmod 644 "$PUBLIC_KEY"

echo
echo "Par de chaves gerado:"
echo "Privada: $PRIVATE_KEY"
echo "Pública: $PUBLIC_KEY"

# ==================================================
# Cadastro no GitLab
# ==================================================

echo
echo "Cadastrando chave pública no GitLab..."

HTTP_STATUS=$(
    curl \
        --config "$API_CONFIG" \
        --silent \
        --show-error \
        --output "$API_RESPONSE" \
        --write-out '%{http_code}' \
        --request POST \
        --data-urlencode "title=$KEY_TITLE" \
        --data-urlencode "key@$PUBLIC_KEY" \
        --data-urlencode "usage_type=auth" \
        "$GITLAB_API"
)

if [[ "$HTTP_STATUS" != "201" ]]; then
    echo
    echo "Erro ao cadastrar chave no GitLab."
    echo "HTTP Status: $HTTP_STATUS"
    jq . "$API_RESPONSE" 2>/dev/null || cat "$API_RESPONSE"
    echo
    echo "As chaves foram mantidas localmente."
    echo "Você pode tentar cadastrar a pública manualmente."
    exit 1
fi

KEY_ID="$(jq -r '.id' "$API_RESPONSE")"

# ==================================================
# Resultado
# ==================================================

echo
echo "=========================================="
echo "         CONCLUÍDO COM SUCESSO!"
echo "=========================================="
echo
echo "Chave cadastrada no GitLab."
echo "ID: $KEY_ID"
echo "Nome: $KEY_TITLE"
echo
echo "CHAVE PRIVADA:"
echo "$PRIVATE_KEY"
echo
echo "CHAVE PÚBLICA:"
echo "$PUBLIC_KEY"
echo
echo "Conteúdo da chave pública:"
echo "------------------------------------------"
cat "$PUBLIC_KEY"
echo "------------------------------------------"
echo
echo "Fingerprint:"
ssh-keygen -lf "$PUBLIC_KEY"
echo
echo "Permissões:"
ls -l "$PRIVATE_KEY" "$PUBLIC_KEY"
echo
echo "IMPORTANTE:"
echo "A chave privada deve ser mantida em segurança."
echo "Não compartilhe ou versione esse arquivo."
echo