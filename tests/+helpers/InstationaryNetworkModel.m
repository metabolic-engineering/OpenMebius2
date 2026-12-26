classdef InstationaryNetworkModel < helpers.BraceNetworkModel
    methods
        function obj = InstationaryNetworkModel()
            obj@helpers.BraceNetworkModel(Convolution=true);
        end

        function S = getS(~)
            S = array2table([1 1;1 0],VariableNames=["a","b"],RowNames=["sum","a"]);
        end

        function types = getSType(~)
            types = ["balance";"independent"];
        end

        function names = getMetaboliteTableMetabolite(~)
            names = "x";
        end
    end
end
