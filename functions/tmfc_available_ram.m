function availableRAM = tmfc_available_ram()

% ========= Task-Modulated Functional Connectivity (TMFC) toolbox =========
%
% Returns the available physical RAM on the local machine in bytes.
% NaN is returned if available RAM cannot be determined.
%
% FORMAT availableRAM = tmfc_available_ram()
%
% Supported operating systems: Windows and Linux.
% The calling function decides how to use the available memory estimate.
%
% =========================================================================
% Copyright (C) 2026 Ruslan Masharipov
% License: GPL-3.0-or-later
% Contact: masharipov@ihb.spb.ru

availableRAM = NaN;
try
    if ispc
        [~,sys] = memory;
        availableRAM = double(sys.PhysicalMemory.Available);
    elseif isunix && ~ismac && exist('/proc/meminfo','file') == 2
        info = fileread('/proc/meminfo');
        tok = regexp(info,'(?m)^MemAvailable:\s+(\d+)\s+kB','tokens','once');
        if ~isempty(tok)
            availableRAM = 1024*str2double(tok{1});
        end
    end
catch
    % Memory detection is best-effort and must not prevent valid runs
    availableRAM = NaN;
end
if ~isscalar(availableRAM) || ~isfinite(availableRAM) || availableRAM < 0
    availableRAM = NaN;
end
end
