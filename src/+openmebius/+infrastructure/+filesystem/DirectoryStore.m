classdef DirectoryStore
    % DIRECTORYSTORE
    % Small filesystem queries used by repositories and legacy adapters.

    methods (Static)

        function assertDirectoryExists(directory)

            directory = string(directory);

            if ~isfolder(directory)
                error( ...
                    "OpenMebius2:DirectoryStore:DirectoryNotFound", ...
                    "The directory %s does not exist.", ...
                    directory);
            end

        end % assertDirectoryExists

        function files = fileList(directory)

            openmebius.infrastructure.filesystem.DirectoryStore ...
                .assertDirectoryExists(directory);

            listing = dir(string(directory));
            listing = listing(~[listing.isdir]);
            files = string({listing.name});

        end % fileList

        function directories = dirList(directory)

            openmebius.infrastructure.filesystem.DirectoryStore ...
                .assertDirectoryExists(directory);

            listing = dir(string(directory));
            listing = listing([listing.isdir]);
            listing = listing(~ismember({listing.name}, {'.', '..'}));
            directories = string({listing.name});

        end % dirList

        function tf = isEmptyDirectory(directory)

            tf = isempty( ...
                openmebius.infrastructure.filesystem.DirectoryStore.fileList( ...
                directory)) && ...
                isempty( ...
                openmebius.infrastructure.filesystem.DirectoryStore.dirList( ...
                directory));

        end % isEmptyDirectory

        function path = absolutePath(path, options)
            % ABSOLUTEPATH Absolute path without "." and "..", without Java.
            % The target need not exist and links are not resolved. An
            % empty path names the base directory, as java.io.File does.

            arguments
                path (1, 1) string
                options.BaseDirectory (1, 1) string = string(pwd)
            end

            if ismissing(path) || ismissing(options.BaseDirectory)
                error( ...
                    "OpenMebius2:DirectoryStore:MissingPath", ...
                    "Specify a path.");
            end

            import openmebius.infrastructure.filesystem.DirectoryStore

            separator = "/";
            base = options.BaseDirectory;

            if ispc
                separator = "\";
                path = replace(path, "/", separator);
                base = replace(base, "/", separator);
            end

            [baseRoot, baseRest] = DirectoryStore.splitRoot(base);

            if ~DirectoryStore.isFullRoot(baseRoot)
                [baseRoot, baseRest] = DirectoryStore.splitRoot( ...
                    DirectoryStore.absolutePath(base));
            end

            [root, rest] = DirectoryStore.splitRoot(path);

            if root == ""
                root = baseRoot;
                rest = baseRest + separator + rest;
            elseif root == separator
                % Windows: the root of the base directory's drive.
                root = extractBefore(baseRoot, 3) + separator;
            elseif ~DirectoryStore.isFullRoot(root)
                % Windows drive-relative path such as C:data.
                if startsWith(baseRoot, root, IgnoreCase = true)
                    rest = baseRest + separator + rest;
                end
                root = root + separator;
            end

            segments = split(rest, separator);
            kept = strings(0, 1);

            for segment = segments(:).'
                if segment == "" || segment == "."
                    continue
                elseif segment == ".."
                    kept = kept(1:end - 1);
                else
                    kept(end + 1) = segment; %#ok<AGROW>
                end
            end

            path = root + strjoin(kept, separator);

        end % absolutePath

    end % methods

    methods (Static, Access = private)

        function [root, rest] = splitRoot(path)

            root = "";
            rest = path;

            if ~ispc
                if startsWith(path, "/")
                    root = "/";
                    rest = extractAfter(path, 1);
                end
                return
            end

            unc = string(regexp(char(path), ...
                '^\\\\[^\\]+\\[^\\]+', 'match', 'once'));

            if strlength(unc) > 0
                root = unc + "\";
                rest = extractAfter(path, strlength(unc));
            elseif ~isempty(regexp(path, "^[A-Za-z]:\\", "once"))
                root = upper(extractBefore(path, 2)) + ":\";
                rest = extractAfter(path, 3);
            elseif ~isempty(regexp(path, "^[A-Za-z]:", "once"))
                root = upper(extractBefore(path, 2)) + ":";
                rest = extractAfter(path, 2);
            elseif startsWith(path, "\")
                root = "\";
                rest = extractAfter(path, 1);
            end

        end % splitRoot

        function tf = isFullRoot(root)

            tf = root ~= "" && (~ispc || endsWith(root, "\") && root ~= "\");

        end % isFullRoot

    end % methods (Static, Access = private)

end % classdef
