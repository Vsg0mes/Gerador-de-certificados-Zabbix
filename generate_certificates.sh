#!/bin/bash

# ================================
# Gerador de Certificados para Agente Zabbix
# ================================

set -e

echo "=== Gerador de Certificados para Agente Zabbix ==="

# ================================
# VERIFICAÇÕES INICIAIS
# ================================
echo "Verificando se está executando com sudo..."
if [[ $EUID -ne 0 ]] && ! sudo -n true 2>/dev/null; then
    echo "Este script precisa ser executado com privilégios de sudo"
    exit 1
fi

# ================================
# CONFIGURAÇÕES
# ================================
echo
echo "=== Configuração do Certificado do Agente ==="

# Solicitar informações do agente
read -p "Digite o hostname do agente Zabbix: " AGENT_HOSTNAME
if [[ -z "$AGENT_HOSTNAME" ]]; then
    echo "ERRO: Hostname do agente é obrigatório"
    exit 1
fi



# Valores padrão para o certificado
COUNTRY="BR"
STATE="SP"
ORGANIZATION="CAZabbix"
OU="Agent"

# Caminhos base
BASE_DIR="/home/azureuser/zabbix/zabbix-docker/zabbixx_ssl/server"


# ================================
# VERIFICAR ESTRUTURA DE DIRETÓRIOS
# ================================
echo
echo "Verificando estrutura de diretórios..."

# Verificar se existe CA
if [[ ! -f "$BASE_DIR/ca.crt" ]] || [[ ! -f "$BASE_DIR/ca.key" ]]; then
    echo "ERRO: Arquivos da CA não encontrados em $BASE_DIR"
    echo "Certificados necessários:"
    echo "  - ca.crt"
    echo "  - ca.key"
    exit 1
fi


# ================================
# MOVER ARQUIVOS ANTIGOS PRIMEIRO (SE EXISTIREM)
# ================================
echo
echo "=== Verificando Arquivos Antigos ==="

# Procurar arquivos antigos na pasta server
OLD_FILES=$(find "$BASE_DIR" -maxdepth 1 -name "*agent*" -type f 2>/dev/null || true)

if [[ -n "$OLD_FILES" ]]; then
    echo "Arquivos antigos encontrados:"
    echo "$OLD_FILES"
    
    # Criar diretório para arquivos antigos se não existir
    OLD_DIR="$BASE_DIR/old_agent_files"
    sudo mkdir -p "$OLD_DIR"
    
    # Garantir permissões corretas no diretório
    sudo chmod 755 "$OLD_DIR"
    
    echo "Movendo arquivos antigos para: $OLD_DIR"
    
    # Mover cada arquivo antigo com tratamento de erro robusto
    for file in $OLD_FILES; do
        if [[ -f "$file" ]]; then
            filename=$(basename "$file")
            echo "Movendo $filename..."
            
            # Garantir que o arquivo pode ser movido
            sudo chmod 644 "$file" 2>/dev/null || true
            
            # Mover com sudo e verificar sucesso
            if sudo mv -f "$file" "$OLD_DIR/"; then
                echo "  ✓ $filename movido com sucesso"
            else
                echo "  ✗ Erro ao mover $filename, tentando abordagem alternativa..."
                # Tentar copiar e remover em caso de falha
                if sudo cp "$file" "$OLD_DIR/" && sudo rm -f "$file"; then
                    echo "  ✓ $filename copiado e removido (método alternativo)"
                else
                    echo "  ✗ Falha total ao processar $filename"
                fi
            fi
        fi
    done
    
    echo "✓ Arquivos antigos organizados em: $OLD_DIR"
else
    echo "Nenhum arquivo antigo encontrado"
fi


# ================================
# CRIAR DIRETÓRIOS NA PASTA SERVER
# ================================
echo
echo "Trabalhando na pasta server: $BASE_DIR"
cd "$BASE_DIR"

echo "Diretório de trabalho: $(pwd)"

# ================================
# GERAR CERTIFICADOS
# ================================
echo
echo "=== Gerando Certificados para $AGENT_HOSTNAME ==="

# 1. Gerar chave privada do agente
echo "1. Gerando chave privada do agente..."
sudo openssl genrsa -out agent.key 4096

# 2. Gerar CSR (Certificate Signing Request)
echo "2. Gerando Certificate Signing Request..."
sudo openssl req -new -key agent.key -out agent.csr \
    -subj "/C=$COUNTRY/ST=$STATE/O=$ORGANIZATION/OU=$OU/CN=$AGENT_HOSTNAME"

# 3. Gerar certificado do agente
echo "3. Gerando certificado do agente..."
sudo openssl x509 -req -in agent.csr \
    -CA "$BASE_DIR/ca.crt" \
    -CAkey "$BASE_DIR/ca.key" \
    -CAcreateserial \
    -out agent.crt \
    -days 365 \
    -sha256

# ================================
# CONFIGURAR PERMISSÕES
# ================================
echo
echo "Configurando permissões dos arquivos..."

# Permissões corretas
sudo chmod 600 agent.key
sudo chmod 644 agent.crt agent.csr ca.crt
sudo chown $USER:$USER agent.* ca.crt
sudo chown $USER:$USER ca.srl

echo "✓ Permissões configuradas"

# ================================
# MOSTRAR INFORMAÇÕES
# ================================
echo
echo "=== Certificados Gerados com Sucesso! ==="

echo
echo "Arquivos criados em: $BASE_DIR"
echo "  - agent.key     (chave privada - 600)"
echo "  - agent.crt     (certificado - 644)"
echo "  - agent.csr     (CSR - 644)"
echo "  - ca.crt        (CA - 644)"
echo "  - ca.srl        (serial - 644)"
echo
echo "=== Conteúdo dos Certificados ==="

echo
echo "--- Certificado do Agente ---"
sudo openssl x509 -in agent.crt -noout -subject -issuer -dates

echo
echo "--- Chave Privada (primeiras linhas) ---"
sudo openssl rsa -in agent.key -noout -text | head -5




# ================================
# INSTRUÇÕES PARA USO
# ================================
echo
echo "=== Próximos Passos ==="
echo
echo "1. NO SERVIDOR AGENTE:"
echo "   - Execute o script install_zabbix_agent_fixed.sh"
echo "   - Quando solicitado, forneça o conteúdo dos certificados:"
echo
echo "   Conteúdo de ca.crt:"
echo "   $(sudo cat $BASE_DIR/ca.crt)"
echo

echo "   Conteúdo de agent.crt:"
echo "   $(sudo cat $BASE_DIR/agent.crt)"
echo
echo "   Conteúdo de agent.key:"
echo "   $(sudo cat $BASE_DIR/agent.key)"
echo
echo "2. CONFIGURAÇÃO DO ZABBIX SERVER:"
echo "   - Configure o host com Hostname: $AGENT_HOSTNAME"
echo "   - Associe aos templates apropriados"
echo
echo "3. TESTE DE CONEXÃO:"
echo "   - No servidor agente: sudo zabbix_agent2 -t system.uptime"
echo "   - Verifique logs: sudo tail -f /var/log/zabbix/zabbix_agent2.log"
echo

echo "=== Arquivos Disponíveis ==="
echo "Certificados do agente: $BASE_DIR"
echo "Certificados da CA: $BASE_DIR"

# ================================
# RESUMO FINAL
# ================================

echo
echo "=== Resumo ==="
echo "✓ Certificado do agente $AGENT_HOSTNAME gerado com sucesso"
echo "✓ Arquivos organizados na pasta $BASE_DIR"
echo "✓ Arquivos antigos movidos para $BASE_DIR/old_agent_files"
echo "✓ Pronto para distribuição aos agentes Zabbix"

echo
echo "Para verificar novamente os certificados:"
echo "  cd $BASE_DIR && ls -la"
