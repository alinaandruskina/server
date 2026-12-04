#!/bin/bash
# Автоматическое функциональное тестирование vcalc_server

SERVER_BIN="./vcalc_server"
CLIENT_BIN="./client_double"
DB_FILE="test_clients.conf"
LOG_FILE="auto_test.log"
PORT=33333
PASS_COUNT=0
FAIL_COUNT=0

# Цвета для вывода
GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

log_result() {
    if [ "$1" == "PASS" ]; then
        echo -e "${GREEN} ПРОЙДЕН${NC}: $2"
        ((PASS_COUNT++))
    else
        echo -e "${RED}❌ ПРОВАЛЕН${NC}: $2"
        ((FAIL_COUNT++))
    fi
}

cleanup() {
    pkill -f "$SERVER_BIN" 2>/dev/null
    sleep 1
    rm -f $LOG_FILE
}

echo "=========================================="
echo "АВТОМАТИЧЕСКОЕ ФУНКЦИОНАЛЬНОЕ ТЕСТИРОВАНИЕ"
echo "Дата: $(date)"
echo "=========================================="

# Подготовка базы данных
echo "user:P@ssW0rd" > $DB_FILE

# ТЕСТ А1: Полный цикл (Happy Path) 
echo ""
echo " Тест А1: Успешная аутентификация и бинарный обмен"
cleanup
$SERVER_BIN --run -p $PORT -d $DB_FILE -l $LOG_FILE &
sleep 2

OUTPUT=$($CLIENT_BIN -H SHA1 -S server 2>&1)
if echo "$OUTPUT" | grep -q "OK" && echo "$OUTPUT" | grep -q "result"; then
    log_result "PASS" "Полный цикл пройден. Получены результаты вычислений."
else
    log_result "FAIL" "Ошибка в полном цикле взаимодействия."
fi
cleanup

# ТЕСТ А2: Ошибка идентификации (неизвестный пользователь)
echo ""
echo " Тест А2: Отказ в выдаче SALT для неизвестного пользователя "
cleanup
$SERVER_BIN --run -p $PORT -d $DB_FILE -l $LOG_FILE &
sleep 2

# Имитация отправки несуществующего логина через nc
ERR_OUTPUT=$(echo -n "ghost" | timeout 2 nc -q 1 127.0.0.1 $PORT 2>&1)
if echo "$ERR_OUTPUT" | grep -qi "ERR"; then
    log_result "PASS" "Сервер вернул ERR для неизвестного пользователя."
else
    log_result "FAIL" "Сервер не обработал ошибку идентификации корректно."
fi
cleanup

#  ТЕСТ А3: Ошибка аутентификации (неверный пароль)
echo ""
echo " Тест А3: Отказ после проверки неверного HASH "
cleanup
echo "user:wrong_password" > wrong_db.conf
$SERVER_BIN --run -p $PORT -d wrong_db.conf -l $LOG_FILE &
sleep 2

AUTH_ERR_OUTPUT=$($CLIENT_BIN -H SHA1 -S server 2>&1)
if echo "$AUTH_ERR_OUTPUT" | grep -qi "ERR\|authentication failed"; then
    log_result "PASS" "Сервер вернул ERR при неверном пароле."
else
    log_result "FAIL" "Сервер пропустил неверную аутентификацию."
fi
rm -f wrong_db.conf
cleanup

# ТЕСТ А4: Проверка формата SALT
echo ""
echo " Тест А4: Корректность генерации SALT16 "
cleanup
$SERVER_BIN --run -p $PORT -d $DB_FILE -l $LOG_FILE &
sleep 2

SALT_OUTPUT=$($CLIENT_BIN -H SHA1 -S server 2>&1)
# Проверяем наличие 16 hex-символов в выводе клиента или логе
if echo "$SALT_OUTPUT" | grep -oE '[0-9A-F]{16}' | head -1 | grep -q .; then
    log_result "PASS" "SALT имеет корректный формат (16 hex-символов)."
else
    log_result "FAIL" "Формат SALT не соответствует требованиям"
fi
cleanup

#  ТЕСТ А5: Устойчивость (10 подключений)
echo ""
echo " Тест А5: Устойчивость к множественным подключениям"
cleanup
$SERVER_BIN --run -p $PORT -d $DB_FILE -l $LOG_FILE &
SERVER_PID=$!
sleep 2

STABLE=true
for i in {1..10}; do
    $CLIENT_BIN -H SHA1 -S server > /dev/null 2>&1
    if ! kill -0 $SERVER_PID 2>/dev/null; then
        STABLE=false
        break
    fi
done

if [ "$STABLE" = true ]; then
    log_result "PASS" "Сервер выдержал 10 последовательных подключений."
else
    log_result "FAIL" "Сервер упал во время стресс-теста."
fi
cleanup

# Итоги
echo ""

echo "ИТОГИ ТЕСТИРОВАНИЯ"

echo -e "Пройдено: ${GREEN}$PASS_COUNT${NC}"
echo -e "Провалено: ${RED}$FAIL_COUNT${NC}"
echo "Всего тестов: $((PASS_COUNT + FAIL_COUNT))"

if [ $FAIL_COUNT -eq 0 ]; then
    echo -e "\n${GREEN}Все тесты пройдены успешно! "
else
    echo -e "\n${RED}Обнаружены ошибки. Требуется доработка.${NC}"
fi
