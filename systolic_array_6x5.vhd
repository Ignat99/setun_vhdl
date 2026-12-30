--------------------------------------------------------------------------------
-- Project:     Clean-Silicon Hardware-in-the-Loop Testbed (Setun-6x5 Array)
-- File:        systolic_array_6x5.vhd
-- Description: Верхний уровень систолической матрицы микроядер 6x5 (30 ядер).
--              Включает двухфазный генератор тактов (Фаза 1 / Фаза 2 "Сетуни"),
--              межсоединения окрестности Мура (3x3) с граничными условиями
--              и одновременный (параллельный) вывод всех регистров X и Y.
--------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.ternary_pkg.all;

entity systolic_array_6x5 is
    generic (
        NUM_ROWS : integer := 5; -- Высота матрицы (индексы 0..4)
        NUM_COLS : integer := 6  -- Ширина матрицы (индексы 0..5)
    );
    port (
        clk        : in  std_logic; -- Системный тактовый сигнал ПЛИС
        rst        : in  std_logic; -- Аппаратный сброс (инициализация Y=0, X=0)

        -- Управление режимом работы матрицы
        ext_cmd_en : in  std_logic; -- '0' = волна инициализации (Паскаль/Симплексы)
                                    -- '1' = командный режим (24 операции / Стирлинг)
        op_code    : in  std_logic_vector(3 downto 0);

        -- Статус завершения волны инициализации (активен через 10 тактов после rst='0')
        init_done  : out std_logic;

        -- Текущие стробы двухфазного питания (выведены наружу для мониторинга/отладки)
        phase1_mon : out std_logic;
        phase2_mon : out std_logic;

        -- Одновременный (параллельный) аппаратный выход всех 30 ячеек!
        -- Формат плоской шины для совместимости с Yosys / синтезом верхнего уровня:
        -- 30 ячеек * 9 тритов * 2 бита = 540 бит на массив X и 540 бит на массив Y.
        -- Индекс ячейки (r, c) в шине: idx = (r * NUM_COLS + c)
        -- Биты ячейки: [(idx + 1)*18 - 1 downto idx*18]
        flat_x_out : out std_logic_vector(NUM_ROWS * NUM_COLS * 18 - 1 downto 0);
        flat_y_out : out std_logic_vector(NUM_ROWS * NUM_COLS * 18 - 1 downto 0)
    );
end entity systolic_array_6x5;

architecture rtl of systolic_array_6x5 is

    -- Внутренний двумерный массив проводов для удобной коммутации окрестности 3x3
    type grid_word9_t is array (0 to NUM_ROWS - 1, 0 to NUM_COLS - 1) of trit_word9_t;

    signal grid_x : grid_word9_t;
    signal grid_y : grid_word9_t;

    -- Регистры двухфазного генератора импульсов "Сетуни"
    signal phase_toggle : std_logic := '0'; -- '0' -> Фаза 1, '1' -> Фаза 2
    signal phase1_en    : std_logic;
    signal phase2_en    : std_logic;

    -- Счётчик тактов распространения волны инициализации (от (0,0) до (4,5) = 9 шагов)
    constant WAVE_LATENCY : integer := (NUM_ROWS - 1) + (NUM_COLS - 1) + 1; -- 10 тактов
    signal   wave_cnt     : integer range 0 to WAVE_LATENCY := 0;

    -- Вспомогательная функция упаковки 9-тритного слова в 18-битный вектор
    function pack_word9(w : trit_word9_t) return std_logic_vector is
        variable res : std_logic_vector(17 downto 0);
    begin
        for t in 0 to SHORT_WORD_WIDTH - 1 loop
            res(t * 2 + 1 downto t * 2) := w(t);
        end loop;
        return res;
    end function;

begin

    ----------------------------------------------------------------------------
    -- 1. Двухфазный генератор тактовых импульсов (Фаза 1 и Фаза 2 в противофазе)
    ----------------------------------------------------------------------------
    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                phase_toggle <= '0';
                wave_cnt     <= 0;
            else
                -- Переключение фаз на каждом такте:
                -- Такт 1: phase_toggle='0' -> активна Фаза 1 (чётные каскады)
                -- Такт 2: phase_toggle='1' -> активна Фаза 2 (нечётные каскады)
                phase_toggle <= not phase_toggle;

                if ext_cmd_en = '0' then
                    if wave_cnt < WAVE_LATENCY then
                        wave_cnt <= wave_cnt + 1;
                    end if;
                else
                    wave_cnt <= 0;
                end if;
            end if;
        end if;
    end process;

    phase1_en  <= (not phase_toggle) when rst = '0' else '0';
    phase2_en  <= phase_toggle       when rst = '0' else '0';

    phase1_mon <= phase1_en;
    phase2_mon <= phase2_en;
    init_done  <= '1' when (wave_cnt = WAVE_LATENCY and rst = '0') else '0';

    ----------------------------------------------------------------------------
    -- 2. Генерация физической сетки 6x5 (30 микроядер pe_cell)
    ----------------------------------------------------------------------------
    GEN_ROWS: for r in 0 to NUM_ROWS - 1 generate
        GEN_COLS: for c in 0 to NUM_COLS - 1 generate

            -- Локальные провода окрестности Мура (8 соседей) для ячейки (r, c)
            signal s_nw, s_n, s_ne : trit_word9_t;
            signal s_w,       s_e  : trit_word9_t;
            signal s_sw, s_s, s_se : trit_word9_t;

            constant CELL_IDX : integer := r * NUM_COLS + c;

        begin
            -- Подключение соседей с проверкой выхода за границы матрицы 6x5
            -- (за границами матрицы подаётся троичный ноль WORD9_ZERO)
            s_nw <= grid_x(r - 1, c - 1) when (r > 0 and c > 0)                      else WORD9_ZERO;
            s_n  <= grid_x(r - 1, c)     when (r > 0)                                else WORD9_ZERO;
            s_ne <= grid_x(r - 1, c + 1) when (r > 0 and c < NUM_COLS - 1)           else WORD9_ZERO;

            s_w  <= grid_x(r,     c - 1) when (c > 0)                                else WORD9_ZERO;
            s_e  <= grid_x(r,     c + 1) when (c < NUM_COLS - 1)                     else WORD9_ZERO;

            s_sw <= grid_x(r + 1, c - 1) when (r < NUM_ROWS - 1 and c > 0)           else WORD9_ZERO;
            s_s   r,
                    COL_ID   => c,
                    MAX_ROWS => NUM_ROWS,
                    MAX_COLS => NUM_COLS
                )
                port map (
                    clk        => clk,
                    rst        => rst,
                    phase1_en  => phase1_en,
                    phase2_en  => phase2_en,
                    ext_cmd_en => ext_cmd_en,
                    op_code    => op_code,
                    in_nw      => s_nw,
                    in_n       => s_n,
                    in_ne      => s_ne,
                    in_w       => s_w,
                    in_e       => s_e,
                    in_sw      => s_sw,
                    in_s       => s_s,
                    in_se      => s_se,
                    out_x      => grid_x(r, c),
                    out_y      => grid_y(r, c)
                );

            -- Вывод значений регистров X и Y на общую параллельную шину матрицы
            flat_x_out((CELL_IDX + 1) * 18 - 1 downto CELL_IDX * 18) <= pack_word9(grid_x(r, c));
            flat_y_out((CELL_IDX + 1) * 18 - 1 downto CELL_IDX * 18) <= pack_word9(grid_y(r, c));

        end generate GEN_COLS;
    end generate GEN_ROWS;

end architecture rtl;
