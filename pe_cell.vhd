--------------------------------------------------------------------------------
-- Project:     Clean-Silicon Hardware-in-the-Loop Testbed (Setun-6x5 Array)
-- File:        pe_cell.vhd
-- Description: Микроядро (Processing Element) троичной вычислительной матрицы.
--              Содержит 9-тритные регистры X и Y, локальный ALU и логику
--              двухфазного тактирования (Фаза 1 / Фаза 2) по принципу "Сетуни".
--------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.ternary_pkg.all;

entity pe_cell is
    generic (
        ROW_ID   : integer := 0;
        COL_ID   : integer := 0;
        MAX_ROWS : integer := 5;
        MAX_COLS : integer := 6
    );
    port (
        clk        : in  std_logic; -- Единый системный тактовый сигнал FPGA
        rst        : in  std_logic; -- Аппаратный сброс (инициализация в троичный 0)

        -- Двухфазные стробы питания/управления (чередуются в противофазе)
        phase1_en  : in  std_logic; -- Импульс первой фазы (для четных каскадов)
        phase2_en  : in  std_logic; -- Импульс второй фазы (для нечетных каскадов)

        -- Управление режимом микроядра
        ext_cmd_en : in  std_logic; -- '0' = волна инициализации, '1' = командный режим
        op_code    : in  std_logic_vector(3 downto 0);

        -- Входные шины X от 8 соседних ячеек (окрестность Мура)
        in_nw      : in  trit_word9_t;
        in_n       : in  trit_word9_t;
        in_ne      : in  trit_word9_t;
        in_w       : in  trit_word9_t;
        in_e       : in  trit_word9_t;
        in_sw      : in  trit_word9_t;
        in_s       : in  trit_word9_t;
        in_se      : in  trit_word9_t;

        -- Прямой параллельный выход регистров X и Y для одновременного чтения
        out_x      : out trit_word9_t;
        out_y      : out trit_word9_t
    );
end entity pe_cell;

architecture rtl of pe_cell is

    -- Внутренние физические регистры микроядра (по 9 тритов = 1 короткое слово)
    signal reg_x      : trit_word9_t := WORD9_ZERO;
    signal reg_y      : trit_word9_t := WORD9_ZERO;

    -- Выходы комбинаторного вычислителя (ALU)
    signal alu_next_x : trit_word9_t;
    signal alu_next_y : trit_word9_t;
    signal alu_valid  : std_logic;

    -- Определение принадлежности ячейки к 1-й или 2-й фазе сдвигающего регистра:
    -- (ROW_ID + COL_ID) mod 2 = 0 -> Фаза 1 (нечетные усилители в терминологии 1..N)
    -- (ROW_ID + COL_ID) mod 2 = 1 -> Фаза 2 (четные усилители в терминологии 1..N)
    constant IS_PHASE1_CELL : boolean := ((ROW_ID + COL_ID) mod 2 = 0);
    signal   active_phase   : std_logic;

begin

    -- Выбор рабочего полупериода для данного микроядра
    active_phase  MAX_ROWS,
            MAX_COLS => MAX_COLS
        )
        port map (
            row_idx    => ROW_ID,
            col_idx    => COL_ID,
            ext_cmd_en => ext_cmd_en,
            op_code    => op_code,
            in_nw      => in_nw,
            in_n       => in_n,
            in_ne      => in_ne,
            in_w       => in_w,
            in_c       => reg_x, -- Текущее значение X самой ячейки
            in_e       => in_e,
            in_sw      => in_sw,
            in_s       => in_s,
            in_se      => in_se,
            in_y       => reg_y,
            out_x      => alu_next_x,
            out_y      => alu_next_y,
            valid_out  => alu_valid
        );

    -- Синхронный процесс обновления регистров X и Y по рабочему полупериоду
    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                -- При включении/сбросе оба регистра устанавливаются в троичный ноль
                reg_x <= WORD9_ZERO;
                reg_y <= WORD9_ZERO;
            elsif (active_phase = '1') and (alu_valid = '1') then
                -- В рабочий полупериод этой фазы фиксируем результат вычислений.
                -- В управляющий полупериод (когда active_phase = '0') регистры
                -- стабильно удерживают сигнал для соседних каскадов другой фазы.
                reg_x <= alu_next_x;
                reg_y <= alu_next_y;
            end if;
        end if;
    end process;

    -- Выдача значений наружу (для соседей и для параллельного считывания матрицы)
    out_x <= reg_x;
    out_y <= reg_y;

end architecture rtl;
