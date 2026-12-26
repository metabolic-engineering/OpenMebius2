classdef JsonFileStore
    % JSONFILESTORE
    % Reads and writes JSON files without depending on legacy status state.
    % object.

    properties (SetAccess = immutable)
        % Sync clients and virus scanners can hold the target file open
        % briefly; replacing it is retried before the write fails.
        ReplaceAttemptCount (1, 1) double ...
            {mustBeInteger, mustBePositive} = 10
        ReplaceRetryDelaySeconds (1, 1) double ...
            {mustBeNonnegative} = 0.2
    end

    methods

        function obj = JsonFileStore(options)

            arguments
                options.ReplaceAttemptCount (1, 1) double ...
                    {mustBeInteger, mustBePositive} = 10
                options.ReplaceRetryDelaySeconds (1, 1) double ...
                    {mustBeNonnegative} = 0.2
            end

            obj.ReplaceAttemptCount = options.ReplaceAttemptCount;
            obj.ReplaceRetryDelaySeconds = options.ReplaceRetryDelaySeconds;

        end % JsonFileStore

        function data = read(~, pathFile)

            arguments
                ~
                pathFile (1, 1) string
            end

            pathFile = string(pathFile);

            if ~isfile(pathFile)
                error( ...
                    "OpenMebius2:JsonFileStore:FileNotFound", ...
                    "The file %s does not exist.", ...
                    pathFile);
            end

            try
                data = jsondecode(fileread(pathFile));
            catch ME
                error( ...
                    "OpenMebius2:JsonFileStore:InvalidJson", ...
                    "The file %s is not a valid JSON file. %s", ...
                    pathFile, ...
                    ME.message);
            end

        end % read

        function writeAtomically(obj, pathFile, data)

            arguments
                obj
                pathFile (1, 1) string
                data
            end

            pathFile = string(pathFile);
            targetDirectory = string(fileparts(pathFile));

            if targetDirectory == ""
                targetDirectory = ".";
            end

            if ~isfolder(targetDirectory)
                error( ...
                    "OpenMebius2:JsonFileStore:DirectoryNotFound", ...
                    "The directory %s does not exist.", ...
                    targetDirectory);
            end

            tempFile = string(tempname(targetDirectory));
            tempFileCleanup = onCleanup( ...
                @() openmebius.infrastructure.filesystem.JsonFileStore ...
                .deleteIfExists(tempFile));

            jsonText = char(jsonencode(data));
            jsonBytes = unicode2native(jsonText, 'UTF-8');

            [fid, openMessage] = fopen(tempFile, 'w');

            if fid < 0
                error( ...
                    "OpenMebius2:JsonFileStore:OpenTempFileFailed", ...
                    "Temporary JSON file cannot be opened: %s (%s)", ...
                    tempFile, ...
                    strtrim(openMessage));
            end

            try
                numWritten = fwrite(fid, jsonBytes, 'uint8');
                closeStatus = fclose(fid);
            catch ME

                if fid >= 0
                    fclose(fid);
                end

                rethrow(ME);
            end

            if numWritten ~= numel(jsonBytes)
                error( ...
                    "OpenMebius2:JsonFileStore:ShortWrite", ...
                    "JSON write was incomplete: %s", ...
                    tempFile);
            end

            if closeStatus ~= 0
                error( ...
                    "OpenMebius2:JsonFileStore:CloseTempFileFailed", ...
                    "Temporary JSON file cannot be closed: %s", ...
                    tempFile);
            end

            [isMoved, moveMessage] = obj.replaceFile(tempFile, pathFile);

            if ~isMoved
                error( ...
                    "OpenMebius2:JsonFileStore:ReplaceFileFailed", ...
                    "JSON file cannot be replaced: %s (%s)", ...
                    pathFile, ...
                    moveMessage);
            end

            clear tempFileCleanup

        end % writeAtomically

    end % methods

    methods (Access = private)

        function [isMoved, moveMessage] = replaceFile(obj, tempFile, pathFile)

            for attempt = 1:obj.ReplaceAttemptCount

                [isMoved, moveMessage] = movefile(tempFile, pathFile, 'f');

                if isMoved
                    return
                end

                if attempt < obj.ReplaceAttemptCount
                    pause(obj.ReplaceRetryDelaySeconds);
                end

            end

            % Windows system messages end with a line break, which would
            % split the log entry around the closing parenthesis.
            moveMessage = strtrim(moveMessage);

        end % replaceFile

    end % methods

    methods (Static, Access = private)

        function deleteIfExists(pathFile)

            if isfile(pathFile)
                delete(pathFile);
            end

        end % deleteIfExists

    end % methods

end % classdef
