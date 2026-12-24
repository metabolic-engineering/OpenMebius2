classdef DirectoryStoreTest < matlab.unittest.TestCase

    methods (TestMethodSetup)

        function addSourcePath(~)

            addpath(fullfile( ...
                fileparts(fileparts(mfilename('fullpath'))), 'src'));

        end

    end

    methods (Test)

        function relativePathUsesBaseDirectory(testCase)

            base = DirectoryStoreTest.root("base");
            path = openmebius.infrastructure.filesystem.DirectoryStore ...
                .absolutePath("project/./data", BaseDirectory = base);

            testCase.verifyEqual(path, fullfile(base, "project", "data"));

        end

        function parentSegmentsAreRemoved(testCase)

            base = DirectoryStoreTest.root("base");
            path = openmebius.infrastructure.filesystem.DirectoryStore ...
                .absolutePath("../other//project/..", BaseDirectory = base);

            testCase.verifyEqual(path, DirectoryStoreTest.root("other"));

        end

        function parentSegmentsStopAtTheRoot(testCase)

            path = openmebius.infrastructure.filesystem.DirectoryStore ...
                .absolutePath(DirectoryStoreTest.root("../../a"));

            testCase.verifyEqual(path, DirectoryStoreTest.root("a"));

        end

        function emptyPathIsTheBaseDirectory(testCase)

            base = DirectoryStoreTest.root("base");
            path = openmebius.infrastructure.filesystem.DirectoryStore ...
                .absolutePath("", BaseDirectory = base + filesep);

            testCase.verifyEqual(path, base);

        end

        function defaultBaseIsTheCurrentFolder(testCase)

            path = openmebius.infrastructure.filesystem.DirectoryStore ...
                .absolutePath("missing-folder");

            testCase.verifyEqual(path, fullfile(string(pwd), "missing-folder"));

        end

        function windowsRootsAreKept(testCase)

            testCase.assumeTrue(ispc);
            store = "openmebius.infrastructure.filesystem.DirectoryStore";
            absolute = @(varargin) feval(store + ".absolutePath", varargin{:});

            testCase.verifyEqual(absolute("c:/Data/../x"), "C:\x");
            testCase.verifyEqual(absolute("C:\"), "C:\");
            testCase.verifyEqual( ...
                absolute("\\server\share\a\..\b"), "\\server\share\b");
            testCase.verifyEqual( ...
                absolute("\top", BaseDirectory = "D:\work"), "D:\top");
            testCase.verifyEqual( ...
                absolute("D:sub", BaseDirectory = "D:\work"), "D:\work\sub");
            testCase.verifyEqual( ...
                absolute("E:sub", BaseDirectory = "D:\work"), "E:\sub");

        end

    end

    methods (Static, Access = private)

        function path = root(relative)

            if ispc
                path = "C:\" + replace(relative, "/", "\");
            else
                path = "/" + relative;
            end

        end

    end

end
