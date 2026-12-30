--------------------------------------------------------------------------------
-- Project:     Clean-Silicon Hardware-in-the-Loop Testbed (Setun-6x5 Array)
-- File:        ternary_alu.vhd
-- Description: Универсальный вычислительный узел микроядра (ALU).
--              Использует окрестность Мура (9 клеток) и координаты ячейки.
--              Реализует инициализацию (копирование, инкремент, закон Паскаля)
--              и базовые операции троичной арифметики "Сетуни".
--------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.ternary_pkg.all;

entity ternary_alu is
    generic (
        MAX_ROWS : integer := 5;
        MAX_COLS : integer := 6
    );
    port (
        -- Координаты центральной ячейки (начинаются с 0)
        row_idx    : in  integer range 0 to MAX_ROWS - 1;
        col_idx    : in  integer range 0 to MAX_COLS - 1;

        -- Режим работы вычислителя:
        -- '0' = Автоматический режим инициализации матрицы (Паскаль / Симплексы)
        -- '1' = Внешний командный режим (для 24 операций Сетуни / чисел Стирлинга)
        ext_cmd_en : in  std_logic;
        op_code    : in  std_logic_vector(3 downto 0); -- Задел под 24 операции

        -- Окрестность 3x3 (значения регистров X всех 9 клеток)
        -- Обозначения по сторонам света:
        -- NW (row-1, col-1) | N (row-1, col) | NE (row-1, col+1)
        -- W  (row,   col-1) | C (row,   col) | E  (row,   col+1)
        -- SW (row+1, col-1) | S (row+1, col) | SE (row+1, col+1)
        in_nw      : in  trit_word9_t;
        in_n       : in  trit_word9_t;
        in_ne      : in  trit_word9_t;
        in_w       : in  trit_word9_t;
        in_c       : in  trit_word9_t; -- Сама центральная ячейка (X)
        in_e       : in  trit_word9_t;
        in_sw      : in  trit_word9_t;
        in_s       : in  trit_word9_t;
        in_se      : in  trit_word9_t;

        -- Регистр Y центральной ячейки (для будущих операций Сетуни)
        in_y       : in  trit_word9_t;

        -- Выходные значения для записи в регистры X и Y
        out_x      : out trit_word9_t;
        out_y      : out trit_word9_t;
        valid_out  : out std_logic -- Признак того, что входные данные от соседей готовы
    );
end entity ternary_alu;

architecture rtl of ternary_alu is

    -- Коды внутренних и будущих операций (задел под архитектуру "Сетунь" и Стирлинга)
    constant CMD_NOP          : std_logic_vector(3 downto 0) := "0000";
    constant CMD_ADD_XY       : std_logic_vector(3 downto 0) := "0001"; -- X + Y
    constant CMD_SUB_XY       : std_logic_vector(3 downto 0) := "0010"; -- X - Y
    constant CMD_NEG_X        : std_logic_vector(3 downto 0) := "0011"; -- -X (инверсия тритов)
    constant CMD_STIRLING_1   : std_logic_vector(3 downto 0) := "0100"; -- Резерв: числа Стирлинга 1-го рода

begin

    -- Комбинаторный вычислительный тракт микроядра
    process(row_idx, col_idx, ext_cmd_en, op_code,
            in_nw, in_n, in_ne, in_w, in_c, in_e, in_sw, in_s, in_se, in_y)
        variable v_operand_a : trit_word9_t;
        variable v_operand_b : trit_word9_t;
    begin
        -- По умолчанию сохраняем текущие значения регистров
        out_x     <= in_c;
        out_y     <= in_y;
        valid_out <= '1';

        if ext_cmd_en = '0' then
            --------------------------------------------------------------------
            -- РЕЖИМ 0: ИНИЦИАЛИЗАЦИЯ МАТРИЦЫ (Единый алгоритм по координатам)
            --------------------------------------------------------------------
            -- 1. Опорная ячейка (0, 0) — источник единицы
            if (row_idx = 0) and (col_idx = 0) then
                out_x <= WORD9_ONE;
                out_y <= WORD9_ZERO;

            -- 2. Нулевая строка (row = 0, col > 0) — копирование слева (W)
            elsif (row_idx = 0) and (col_idx > 0) then
                out_x <= in_w;
                out_y <= WORD9_ZERO;

            -- 3. Нулевой столбец (col = 0, row > 0) — копирование сверху (N)
            elsif (col_idx = 0) and (row_idx > 0) then
                out_x <= in_n;
                out_y <= WORD9_ZERO;

            -- 4. Первая строка (row = 1, col >= 1) — натуральный ряд: левый (W) + 1
            --    Примечание: для (1, 1) слева находится (1, 0) = 1, поэтому 1 + 1 = 2!
            elsif (row_idx = 1) and (col_idx >= 1) then
                out_x <= inc_word9(in_w);
                out_y <= WORD9_ZERO;

            -- 5. Первый столбец (col = 1, row > 1) — натуральный ряд: верхний (N) + 1
            --    Симметрично первой строке!
            elsif (col_idx = 1) and (row_idx > 1) then
                out_x <= inc_word9(in_n);
                out_y <= WORD9_ZERO;

            -- 6. Внутренняя область матрицы (row >= 2 и col >= 2):
            --    Закон треугольника Паскаля / Симплексов (3-я, 4-я и 5-я строки)
            --    X(row, col) = X(row-1, col) + X(row, col-1) = N + W
            else
                out_x <= add_word9(in_n, in_w);
                out_y <= WORD9_ZERO;
            end if;

        else
            --------------------------------------------------------------------
            -- РЕЖИМ 1: ВЫПОЛНЕНИЕ КОМАНД МИКРОЯДРА (Задел под Сетунь / Стирлинга)
            --------------------------------------------------------------------
            case op_code is
                when CMD_ADD_XY =>
                    out_x <= add_word9(in_c, in_y);

                when CMD_SUB_XY =>
                    out_x <= add_word9(in_c, neg_word9(in_y));

                when CMD_NEG_X =>
                    out_x <= neg_word9(in_c);

                when CMD_STIRLING_1 =>
                    -- Задел под беззнаковые числа Стирлинга 1-го рода:
                    -- c(n, k) = (n - 1) * c(n - 1, k) + c(n - 1, k - 1)
                    -- В терминах окрестности: (row_idx - 1) * in_n + in_nw
                    -- (Будет подключено при добавлении блока умножения Сетуни)
                    out_x <= add_word9(in_nw, in_n);

                when others =>
                    out_x <= in_c;
                    out_y <= in_y;
            end case;
        end if;
    end process;

end architecture rtl;
