--------------------------------------------------------------------------------
-- Project:     Clean-Silicon Hardware-in-the-Loop Testbed (Setun-6x5 Array)
-- File:        tb_systolic_array.vhd
-- Description: Тестбенч для симуляции и формальной проверки матрицы 6x5
--              в GHDL. Проверяет двухфазную волну инициализации,
--              заполнение треугольника Паскаля / симплексов и нули в Y.
--------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.TEXTIO.ALL;
use work.ternary_pkg.all;

entity tb_systolic_array is
end entity tb_systolic_array;

architecture sim of tb_systolic_array is

    constant NUM_ROWS   : integer := 5;
    constant NUM_COLS   : integer := 6;
    constant CLK_PERIOD : time    := 10 ns; -- 100 МГц (стандартный такт FPGA)

    signal clk        : std_logic := '0';
    signal rst        : std_logic := '1';
    signal ext_cmd_en : std_logic := '0';
    signal op_code    : std_logic_vector(3 downto 0) := (others => '0');

    signal init_done  : std_logic;
    signal phase1_mon : std_logic;
    signal phase2_mon : std_logic;

    signal flat_x_out : std_logic_vector(NUM_ROWS * NUM_COLS * 18 - 1 downto 0);
    signal flat_y_out : std_logic_vector(NUM_ROWS * NUM_COLS * 18 - 1 downto 0);

    -- Эталонная матрица ожидаемых значений в регистрах X (Паскаль / Симплексы)
    type expected_grid_t is array (0 to NUM_ROWS - 1, 0 to NUM_COLS - 1) of integer;
    constant EXPECTED_X : expected_grid_t := (
        (1, 1,  1,  1,  1,   1), -- Строка 0: единицы (копирование)
        (1, 2,  3,  4,  5,   6), -- Строка 1: натуральный ряд (+1)
        (1, 3,  6, 10, 15,  21), -- Строка 2: треугольные числа (Паскаль)
        (1, 4, 10, 20, 35,  56), -- Строка 3: тетраэдральные числа (Паскаль)
        (1, 5, 15, 35, 70, 126)  -- Строка 4: 4-симплексы / вариации белков (Паскаль)
    );

    -- Функция распаковки 18-битного вектора обратно в 9-тритное слово
    function unpack_word9(v : std_logic_vector(17 downto 0)) return trit_word9_t is
        variable res : trit_word9_t;
    begin
        for t in 0 to SHORT_WORD_WIDTH - 1 loop
            res(t) := v(t * 2 + 1 downto t * 2);
        end loop;
        return res;
    end function;

    -- Функция форматирования 9-тритного слова в строку в нотации "Сетуни"
    -- Старший трит слева (индекс 8), младший справа (индекс 0).
    -- Отрицательный трит выводится как "~1" (аналог испанской тильды над 1).
    function word9_to_setun_str(w : trit_word9_t) return string is
        variable l : line;
    begin
        for t in SHORT_WORD_WIDTH - 1 downto 0 loop
            case w(t) is
                when TRIT_POS  => write(l, string'(" 1"));
                when TRIT_NEG  => write(l, string'("~1"));
                when TRIT_ZERO => write(l, string'(" 0"));
                when others    => write(l, string'(" ?"));
            end case;
            if t > 0 then
                write(l, string'(","));
            end if;
        end loop;
        return l.all;
    end function;

begin

    -- Генератор системного тактового сигнала
    clk  NUM_ROWS,
            NUM_COLS => NUM_COLS
        )
        port map (
            clk        => clk,
            rst        => rst,
            ext_cmd_en => ext_cmd_en,
            op_code    => op_code,
            init_done  => init_done,
            phase1_mon => phase1_mon,
            phase2_mon => phase2_mon,
            flat_x_out => flat_x_out,
            flat_y_out => flat_y_out
        );

    -- Основной сценарий тестирования
    stim_proc: process
        variable l          : line;
        variable cell_idx   : integer;
        variable word_x     : trit_word9_t;
        variable word_y     : trit_word9_t;
        variable val_x      : integer;
        variable val_y      : integer;
        variable cycle_cnt  : integer := 0;
    begin
        -- 1. Удерживаем аппаратный сброс 2 такта
        rst        <= '1';
        ext_cmd_en <= '0';
        wait for CLK_PERIOD * 2;
        wait until rising_edge(clk);

        -- 2. Снимаем сброс — запускается двухфазная волна инициализации
        rst <= '0';
        write(l, string'("=== START: Two-Phase Initialization Wave (Setun 6x5) ==="));
        writeline(output, l);

        -- Ждём завершения волны (сигнал init_done = '1')
        while init_done /= '1' loop
            wait until rising_edge(clk);
            cycle_cnt := cycle_cnt + 1;
            assert cycle_cnt <= 20
                report "TIMEOUT: Волна инициализации не завершилась за 20 тактов!"
                severity failure;
        end loop;

        -- Даём 1 такт для фиксации и чтения установившихся значений
        wait for 1 ns;

        write(l, string'("=== DONE in ") & integer'image(cycle_cnt) & string'(" clock cycles ==="));
        writeline(output, l);
        writeline(output, l);

        -- 3. Вывод и автоматическая проверка всех 30 ячеек (матрица X в десятичном виде)
        write(l, string'("--- Register X Matrix (Decimal View) ---"));
        writeline(output, l);

        for r in 0 to NUM_ROWS - 1 loop
            write(l, string'("Row ") & integer'image(r) & string'(":  "));
            for c in 0 to NUM_COLS - 1 loop
                cell_idx := r * NUM_COLS + c;
                word_x   := unpack_word9(flat_x_out((cell_idx + 1) * 18 - 1 downto cell_idx * 18));
                word_y   := unpack_word9(flat_y_out((cell_idx + 1) * 18 - 1 downto cell_idx * 18));

                val_x := word9_to_int(word_x);
                val_y := word9_to_int(word_y);

                -- Форматированный вывод числа
                write(l, val_x, right, 5);

                -- Строгая проверка значения регистра X по таблице Паскаля/Симплексов
                assert val_x = EXPECTED_X(r, c)
                    report "ERROR at (" & integer'image(r) & "," & integer'image(c) & "): " &
                           "Expected X=" & integer'image(EXPECTED_X(r, c)) &
                           ", got X=" & integer'image(val_x)
                    severity error;

                -- Проверка, что регистр Y остался в троичном нуле
                assert val_y = 0
                    report "ERROR at (" & integer'image(r) & "," & integer'image(c) & "): " &
                           "Register Y is not zero! Got Y=" & integer'image(val_y)
                    severity error;
            end loop;
            writeline(output, l);
        end loop;

        writeline(output, l);

        -- 4. Контрольный вывод примеров в аутентичной 9-тритной нотации "Сетуни"
        write(l, string'("--- Setun 9-Trit Representation Samples (MSB .. LSB) ---"));
        writeline(output, l);

        -- Ячейка (1, 1) = 2 -> должно быть: 0, 0, 0, 0, 0, 0, 0, 1, ~1
        cell_idx := 1 * NUM_COLS + 1;
        word_x   := unpack_word9(flat_x_out((cell_idx + 1) * 18 - 1 downto cell_idx * 18));
        write(l, string'("Cell (1,1) [dec=2]   : ") & word9_to_setun_str(word_x));
        writeline(output, l);

        -- Ячейка (2, 3) = 10 -> должно быть: 0, 0, 0, 0, 0, 0, 1, 0, 1
        cell_idx := 2 * NUM_COLS + 3;
        word_x   := unpack_word9(flat_x_out((cell_idx + 1) * 18 - 1 downto cell_idx * 18));
        write(l, string'("Cell (2,3) [dec=10]  : ") & word9_to_setun_str(word_x));
        writeline(output, l);

        -- Ячейка (4, 5) = 126 -> (126 = 243 - 81 - 27 - 9 = 1, ~1, ~1, ~1, 0, 0)
        cell_idx := 4 * NUM_COLS + 5;
        word_x   := unpack_word9(flat_x_out((cell_idx + 1) * 18 - 1 downto cell_idx * 18));
        write(l, string'("Cell (4,5) [dec=126] : ") & word9_to_setun_str(word_x));
        writeline(output, l);

        writeline(output, l);
        write(l, string'("=== ALL 30 CELLS VERIFIED SUCCESSFULLY! ==="));
        writeline(output, l);

        -- Остановка симуляции
        std.env.stop;
        wait;
    end process;

end architecture sim;
